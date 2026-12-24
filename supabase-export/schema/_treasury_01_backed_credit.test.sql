BEGIN;

CREATE TABLE IF NOT EXISTS public.credit_treasury_table (
  currency text PRIMARY KEY DEFAULT 'ADC',
  available numeric NOT NULL DEFAULT 0,
  outstanding numeric NOT NULL DEFAULT 0,
  waiting numeric NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.credit_treasury_ledger_table (
  entry_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_at timestamptz NOT NULL DEFAULT now(),
  kind text NOT NULL CHECK (kind IN ('fund', 'mint', 'spend', 'expire', 'void')),
  source text,
  amount numeric NOT NULL CHECK (amount > 0),
  redeem_code_id uuid, pools_id uuid, users_id uuid,
  note text,
  available_after numeric NOT NULL,
  outstanding_after numeric NOT NULL
);
CREATE INDEX IF NOT EXISTS credit_treasury_ledger_time ON public.credit_treasury_ledger_table (created_at DESC);
ALTER TABLE public.credit_treasury_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.credit_treasury_ledger_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.credit_treasury_table, public.credit_treasury_ledger_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._treasury_ledger_append_only() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN RAISE EXCEPTION 'credit_treasury_ledger_table is append-only'; END $f$;
DROP TRIGGER IF EXISTS treasury_ledger_append_only ON public.credit_treasury_ledger_table;
CREATE TRIGGER treasury_ledger_append_only BEFORE UPDATE OR DELETE ON public.credit_treasury_ledger_table
  FOR EACH ROW EXECUTE FUNCTION public._treasury_ledger_append_only();

ALTER TABLE public.redeem_code_table ADD COLUMN IF NOT EXISTS redeem_code_backing text;      -- backed | waiting | derived | host | legacy
ALTER TABLE public.redeem_code_table ADD COLUMN IF NOT EXISTS redeem_code_closed_at timestamptz;  -- expiry handled

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('treasury_fee_share', '0.20', 'Share of Academix''s kept game fee that funds the play-credit treasury (_treasury_01).')
ON CONFLICT (config_key) DO NOTHING;

-- One movement: balances and its ledger row together.
CREATE OR REPLACE FUNCTION public._treasury_post(p_kind text, p_amount numeric, p_source text DEFAULT NULL, p_code uuid DEFAULT NULL,
    p_pool uuid DEFAULT NULL, p_user uuid DEFAULT NULL, p_note text DEFAULT NULL)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE t credit_treasury_table;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN; END IF;
  INSERT INTO credit_treasury_table (currency) VALUES ('ADC') ON CONFLICT (currency) DO NOTHING;
  SELECT * INTO t FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
  CASE p_kind
    WHEN 'fund'   THEN t.available := t.available + p_amount;
    WHEN 'mint'   THEN t.available := t.available - p_amount; t.outstanding := t.outstanding + p_amount;
    WHEN 'spend'  THEN t.outstanding := t.outstanding - p_amount;
    WHEN 'expire' THEN t.outstanding := t.outstanding - p_amount; t.available := t.available + p_amount;
    WHEN 'void'   THEN t.outstanding := t.outstanding - p_amount;
  END CASE;
  UPDATE credit_treasury_table SET available = t.available, outstanding = GREATEST(t.outstanding, 0), updated_at = now() WHERE currency = 'ADC';
  INSERT INTO credit_treasury_ledger_table (kind, source, amount, redeem_code_id, pools_id, users_id, note, available_after, outstanding_after)
  VALUES (p_kind, p_source, p_amount, p_code, p_pool, p_user, p_note, t.available, GREATEST(t.outstanding, 0));
END $f$;

-- Every credit is born here: minted against backing, or waiting for it.
CREATE OR REPLACE FUNCTION public._treasury_on_credit() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_avail numeric;
BEGIN
  IF NEW.redeem_code_backing IS NOT NULL THEN RETURN NEW; END IF;          -- set by the caller (tests, imports)
  IF NEW.redeem_code_source = 'ENTRY' OR NEW.redeem_code_description = 'USER CODE' THEN
    NEW.redeem_code_backing := 'derived';                                   -- split off a credit already backed
    RETURN NEW;
  END IF;
  IF NEW.redeem_code_source = 'GROUP' THEN                                  -- a host's own money backs it
    PERFORM _treasury_post('fund', NEW.redeem_code_amount, 'host', NEW.redeem_code_id, NULL, NEW.users_id);
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, 'GROUP', NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'host';
    RETURN NEW;
  END IF;
  INSERT INTO credit_treasury_table (currency) VALUES ('ADC') ON CONFLICT (currency) DO NOTHING;
  SELECT available INTO v_avail FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
  IF v_avail >= NEW.redeem_code_amount THEN
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, coalesce(NEW.redeem_code_source, 'VOUCHER'), NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'backed';
  ELSE
    NEW.redeem_code_backing := 'waiting';
    NEW.redeem_code_active := FALSE;                                         -- usable once backed
    UPDATE credit_treasury_table SET waiting = waiting + NEW.redeem_code_amount, updated_at = now() WHERE currency = 'ADC';
  END IF;
  RETURN NEW;
END $f$;
DROP TRIGGER IF EXISTS treasury_on_credit ON public.redeem_code_table;
CREATE TRIGGER treasury_on_credit BEFORE INSERT ON public.redeem_code_table FOR EACH ROW EXECUTE FUNCTION public._treasury_on_credit();

-- Waiting credits, oldest first, as far as the backing goes; each gets at least 7 days from release.
CREATE OR REPLACE FUNCTION public._treasury_release_waiting() RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE c record; n int := 0; v_avail numeric;
BEGIN
  FOR c IN SELECT redeem_code_id, redeem_code_amount, redeem_code_source, users_id, redeem_code_expires FROM redeem_code_table
            WHERE redeem_code_backing = 'waiting' ORDER BY redeem_code_created_at FOR UPDATE LOOP
    SELECT available INTO v_avail FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
    EXIT WHEN v_avail < c.redeem_code_amount;
    PERFORM _treasury_post('mint', c.redeem_code_amount, coalesce(c.redeem_code_source, 'VOUCHER'), c.redeem_code_id, NULL, c.users_id, 'released from waiting');
    UPDATE credit_treasury_table SET waiting = GREATEST(waiting - c.redeem_code_amount, 0) WHERE currency = 'ADC';
    UPDATE redeem_code_table SET redeem_code_backing = 'backed', redeem_code_active = TRUE,
           redeem_code_expires = CASE WHEN redeem_code_expires IS NULL THEN NULL ELSE GREATEST(redeem_code_expires, now() + interval '7 days') END
     WHERE redeem_code_id = c.redeem_code_id;
    n := n + 1;
  END LOOP;
  RETURN n;
END $f$;

-- A credit seat confirmed at settlement: its backing moves into the pot (the part that paid the seat).
CREATE OR REPLACE FUNCTION public._treasury_on_seat() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_amount numeric; v_backing text; v_pool uuid; v_price numeric;
BEGIN
  SELECT c.redeem_code_amount, c.redeem_code_backing INTO v_amount, v_backing FROM redeem_code_table c WHERE c.redeem_code_id = NEW.redeem_code_id;
  IF v_backing IS NULL OR v_backing = 'waiting' THEN RETURN NULL; END IF;
  SELECT m.pools_id, ch.challenge_price INTO v_pool, v_price FROM pools_members_table m
    JOIN pools_table p ON p.pools_id = m.pools_id JOIN challenge_table ch ON ch.challenge_id = p.challenge_id
   WHERE m.redeemable_id = NEW.redeemable_id LIMIT 1;
  PERFORM _treasury_post('spend', LEAST(v_amount, coalesce(v_price, v_amount)), v_backing, NEW.redeem_code_id, v_pool, NEW.users_id);
  RETURN NULL;
END $f$;
DROP TRIGGER IF EXISTS treasury_on_seat ON public.redeemable_table;
CREATE TRIGGER treasury_on_seat AFTER UPDATE OF redeemable_status ON public.redeemable_table FOR EACH ROW
  WHEN (OLD.redeemable_status IS DISTINCT FROM 'RedeemableStatus.success' AND NEW.redeemable_status = 'RedeemableStatus.success')
  EXECUTE FUNCTION public._treasury_on_seat();

-- A pool financially closed: the fee share funds the treasury, then waiting credits are released.
CREATE OR REPLACE FUNCTION public._treasury_on_settle() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_share numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'treasury_fee_share')::numeric, 0);
BEGIN
  IF coalesce(NEW.pools_platform_kept, 0) > 0 AND v_share > 0 THEN
    PERFORM _treasury_post('fund', round(NEW.pools_platform_kept * v_share, 2), 'fees', NULL, NEW.pools_id);
    PERFORM _treasury_release_waiting();
  END IF;
  RETURN NULL;
END $f$;
DROP TRIGGER IF EXISTS treasury_on_settle ON public.pools_table;
CREATE TRIGGER treasury_on_settle AFTER UPDATE OF pools_ledger_written_at ON public.pools_table FOR EACH ROW
  WHEN (OLD.pools_ledger_written_at IS NULL AND NEW.pools_ledger_written_at IS NOT NULL)
  EXECUTE FUNCTION public._treasury_on_settle();

-- Daily: the unused part of expired credits goes back (void for pre-treasury credits); spent-out credits close.
CREATE OR REPLACE FUNCTION public._treasury_expire() RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE u uuid; l record; v_backing text; n int := 0;
BEGIN
  FOR u IN SELECT DISTINCT users_id FROM redeem_code_table
            WHERE redeem_code_closed_at IS NULL AND redeem_code_backing IN ('backed', 'host', 'legacy')
              AND (redeem_code_expires < now() OR NOT redeem_code_active) LOOP
    FOR l IN SELECT * FROM _play_credit_lots(u) WHERE NOT live LOOP
      SELECT redeem_code_backing INTO v_backing FROM redeem_code_table
       WHERE redeem_code_id = l.code_id AND redeem_code_closed_at IS NULL AND redeem_code_backing IN ('backed', 'host', 'legacy');
      CONTINUE WHEN v_backing IS NULL;
      -- still paying an entry that has not settled: leave it for tomorrow
      CONTINUE WHEN EXISTS (SELECT 1 FROM play_credit_hold_table h JOIN redeemable_table r ON r.redeem_code_id = h.entry_code_id
                             WHERE h.source_code_id = l.code_id AND h.returned_at IS NULL AND r.redeemable_status = 'RedeemableStatus.pending');
      IF l.remaining > 0 THEN
        PERFORM _treasury_post(CASE WHEN v_backing = 'legacy' THEN 'void' ELSE 'expire' END, l.remaining, v_backing, l.code_id, NULL, u);
      END IF;
      UPDATE redeem_code_table SET redeem_code_closed_at = now() WHERE redeem_code_id = l.code_id;
      n := n + 1;
    END LOOP;
  END LOOP;
  PERFORM _treasury_release_waiting();
  RETURN n;
END $f$;

-- Administrators: money in (advert, sponsor, owner), and the overview.
CREATE OR REPLACE FUNCTION public.treasury_fund(p_amount numeric, p_source text, p_note text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_released int;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  IF p_source NOT IN ('advert', 'sponsor', 'owner') OR coalesce(p_amount, 0) <= 0 THEN RETURN jsonb_build_object('status', 'Treasury.bad_request'); END IF;
  PERFORM _treasury_post('fund', p_amount, p_source, NULL, NULL, auth.uid(), p_note);
  v_released := _treasury_release_waiting();
  RETURN jsonb_build_object('status', 'Treasury.ok', 'released', v_released) || (SELECT to_jsonb(t) - 'currency' FROM credit_treasury_table t WHERE currency = 'ADC');
END $f$;

CREATE OR REPLACE FUNCTION public.treasury_overview(p_days int DEFAULT 30)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Treasury.ok',
    'balances', coalesce((SELECT to_jsonb(t) - 'currency' FROM credit_treasury_table t WHERE currency = 'ADC'), '{}'::jsonb),
    'flows', coalesce((SELECT jsonb_agg(x) FROM (SELECT kind, coalesce(source, '') AS source, sum(amount) AS amount, count(*) AS entries
                         FROM credit_treasury_ledger_table WHERE created_at > now() - make_interval(days => LEAST(GREATEST(coalesce(p_days, 30), 1), 365))
                         GROUP BY 1, 2 ORDER BY 1, 3 DESC) x), '[]'::jsonb),
    'recent', coalesce((SELECT jsonb_agg(y) FROM (SELECT created_at, kind, source, amount, note, available_after, outstanding_after
                          FROM credit_treasury_ledger_table ORDER BY created_at DESC LIMIT 50) y), '[]'::jsonb));
END $f$;

REVOKE ALL ON FUNCTION public._treasury_post(text, numeric, text, uuid, uuid, uuid, text), public._treasury_release_waiting(), public._treasury_expire() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.treasury_fund(numeric, text, text), public.treasury_overview(int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.treasury_fund(numeric, text, text), public.treasury_overview(int) TO authenticated, service_role;

-- Credits from before the treasury: acknowledged once, so spending and expiring them balance (expiry voids them).
UPDATE public.redeem_code_table SET redeem_code_backing = CASE WHEN redeem_code_source = 'ENTRY' OR redeem_code_description = 'USER CODE' THEN 'derived' ELSE 'legacy' END
 WHERE redeem_code_backing IS NULL;
DO $o$ DECLARE v_open numeric := 0; u uuid; l record;
BEGIN
  -- the past settled once: legacy credits already used or expired are closed; what is still live is acknowledged
  FOR u IN SELECT DISTINCT users_id FROM redeem_code_table WHERE redeem_code_backing = 'legacy' AND users_id IS NOT NULL LOOP
    FOR l IN SELECT * FROM _play_credit_lots(u) LOOP
      CONTINUE WHEN NOT EXISTS (SELECT 1 FROM redeem_code_table WHERE redeem_code_id = l.code_id AND redeem_code_backing = 'legacy');
      IF l.live THEN
        v_open := v_open + l.remaining + coalesce((SELECT sum(h.amount) FROM play_credit_hold_table h JOIN redeemable_table r ON r.redeem_code_id = h.entry_code_id
                                                    WHERE h.source_code_id = l.code_id AND h.returned_at IS NULL AND r.redeemable_status = 'RedeemableStatus.pending'), 0);
      ELSE
        UPDATE redeem_code_table SET redeem_code_closed_at = now() WHERE redeem_code_id = l.code_id;
      END IF;
    END LOOP;
  END LOOP;
  -- legacy codes outside the lots (used whole the old way, or with winning rules) are closed too
  UPDATE redeem_code_table c SET redeem_code_closed_at = now()
   WHERE c.redeem_code_backing = 'legacy' AND c.redeem_code_closed_at IS NULL
     AND (c.redeem_code_rule_id IS NOT NULL OR EXISTS (SELECT 1 FROM redeemable_table r WHERE r.redeem_code_id = c.redeem_code_id AND r.redeemable_status = 'RedeemableStatus.success'));
  IF v_open > 0 AND NOT EXISTS (SELECT 1 FROM credit_treasury_ledger_table WHERE source = 'opening_legacy') THEN
    PERFORM _treasury_post('fund', v_open, 'opening_legacy', NULL, NULL, NULL, 'credits issued before the treasury, acknowledged');
    PERFORM _treasury_post('mint', v_open, 'opening_legacy', NULL, NULL, NULL, 'credits issued before the treasury, acknowledged');
  END IF;
END $o$;

SELECT cron.schedule('treasury-expire', '30 1 * * *', 'SELECT public._treasury_expire()');

CREATE OR REPLACE FUNCTION public.play_credit_summary(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: your play credit for the Payment page: the total, the switch, each live credit (where it
-- came from, what is left, when it expires) and the 30 most recent used or expired ones.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Credit.sign_in');
  END IF;
  RETURN (
    WITH l AS (SELECT * FROM _play_credit_lots(v_user))
    SELECT jsonb_build_object(
      'status', 'Credit.ok',
      'auto_use', COALESCE((SELECT auto_use FROM play_credit_setting_table WHERE users_id = v_user), TRUE),
      'balance', COALESCE((SELECT sum(remaining) FROM l WHERE live), 0),
      'next_expiry', (SELECT min(expires) FROM l WHERE live),
      'credits', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', code_id, 'description', description, 'source', source,
                'amount', amount, 'remaining', remaining, 'expires', expires, 'created_at', created_at) ORDER BY expires NULLS LAST, created_at)
                FROM l WHERE live), '[]'::jsonb),
      -- _treasury_01: credits earned but not yet backed by the treasury: on their way, never shown as expired
      'waiting_total', COALESCE((SELECT sum(c.redeem_code_amount) FROM redeem_code_table c WHERE c.users_id = v_user AND c.redeem_code_backing = 'waiting'), 0),
      'waiting', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', c.redeem_code_id, 'description', c.redeem_code_description, 'source', c.redeem_code_source,
                'amount', c.redeem_code_amount, 'created_at', c.redeem_code_created_at) ORDER BY c.redeem_code_created_at)
                FROM redeem_code_table c WHERE c.users_id = v_user AND c.redeem_code_backing = 'waiting'), '[]'::jsonb),
      'history', COALESCE((SELECT jsonb_agg(x.j ORDER BY x.created_at DESC) FROM (
                SELECT jsonb_build_object('id', code_id, 'description', description, 'source', source, 'amount', amount,
                  'remaining', remaining, 'expires', expires, 'created_at', created_at,
                  'state', CASE WHEN remaining <= 0 THEN 'used' ELSE 'expired' END) AS j, created_at
                FROM l WHERE NOT live AND NOT EXISTS (SELECT 1 FROM redeem_code_table c WHERE c.redeem_code_id = l.code_id AND c.redeem_code_backing = 'waiting')
                ORDER BY created_at DESC LIMIT 30) x), '[]'::jsonb)));
END;
$function$;

DO $t$ DECLARE v_user uuid; v_admin uuid; c1 jsonb; c2 jsonb; c3 jsonb; t0 record; t record; v_code uuid; v_back text; v_act boolean; v_n int;
BEGIN
  SELECT users_id INTO v_user FROM users_table LIMIT 1;
  SELECT users_id INTO v_admin FROM users_table WHERE public._is_examiner(users_id) LIMIT 1;
  SELECT * INTO t0 FROM credit_treasury_table WHERE currency = 'ADC';
  -- nothing funded yet beyond the legacy acknowledgement: a new credit waits, inactive
  c1 := _play_credit(v_user, 300, 'LEVEL', now() + interval '7 days', 'LEVEL');
  SELECT redeem_code_backing, redeem_code_active INTO v_back, v_act FROM redeem_code_table WHERE redeem_code_id = (c1->>'redeem_code_id')::uuid;
  IF (SELECT available FROM credit_treasury_table) < 300 AND (v_back <> 'waiting' OR v_act) THEN RAISE EXCEPTION 'TEST an unbacked credit was usable'; END IF;
  -- money comes in (an owner top-up): the waiting credit is released and backed
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  IF treasury_fund(1000, 'owner', 'test')->>'status' <> 'Treasury.ok' THEN RAISE EXCEPTION 'TEST fund refused'; END IF;
  SELECT redeem_code_backing, redeem_code_active INTO v_back, v_act FROM redeem_code_table WHERE redeem_code_id = (c1->>'redeem_code_id')::uuid;
  IF v_back <> 'backed' OR NOT v_act THEN RAISE EXCEPTION 'TEST waiting credit not released: % %', v_back, v_act; END IF;
  SELECT * INTO t FROM credit_treasury_table;
  IF t.available <> t0.available + 700 OR t.outstanding <> t0.outstanding + 300 THEN RAISE EXCEPTION 'TEST balances after fund+release: % %', t.available, t.outstanding; END IF;
  -- a second credit, backed at once
  c2 := _play_credit(v_user, 200, 'REPORT', now() + interval '7 days', 'REPORT');
  IF (SELECT redeem_code_backing FROM redeem_code_table WHERE redeem_code_id = (c2->>'redeem_code_id')::uuid) <> 'backed' THEN RAISE EXCEPTION 'TEST not minted'; END IF;
  -- an entry amount is not new money
  INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, users_id, redeem_code_source) VALUES ('ENTRY-TEST-1', 100, v_user, 'ENTRY') RETURNING redeem_code_id INTO v_code;
  IF (SELECT redeem_code_backing FROM redeem_code_table WHERE redeem_code_id = v_code) <> 'derived' OR (SELECT outstanding FROM credit_treasury_table) <> t0.outstanding + 500 THEN RAISE EXCEPTION 'TEST entry code minted'; END IF;
  -- a host-funded reward funds itself
  c3 := _play_credit(v_user, 50, 'GROUP', now() + interval '30 days', 'GROUP');
  IF (SELECT available FROM credit_treasury_table) <> t0.available + 500 THEN RAISE EXCEPTION 'TEST host reward drew on the treasury'; END IF;
  -- a credit seat confirmed: its backing goes to the pot
  INSERT INTO redeemable_table (redeem_code_id, users_id, redeemable_status) VALUES ((c2->>'redeem_code_id')::uuid, v_user, 'RedeemableStatus.pending');
  UPDATE redeemable_table SET redeemable_status = 'RedeemableStatus.success' WHERE redeem_code_id = (c2->>'redeem_code_id')::uuid;
  IF (SELECT outstanding FROM credit_treasury_table) <> t0.outstanding + 550 - 200 THEN RAISE EXCEPTION 'TEST spend: %', (SELECT outstanding FROM credit_treasury_table); END IF;
  -- an expired credit returns its unused part
  UPDATE redeem_code_table SET redeem_code_expires = now() - interval '2 days' WHERE redeem_code_id = (c1->>'redeem_code_id')::uuid;
  PERFORM _treasury_expire();
  SELECT * INTO t FROM credit_treasury_table;
  IF t.available <> t0.available + 500 + 300 OR t.outstanding <> t0.outstanding + 50 THEN RAISE EXCEPTION 'TEST expire: % %', t.available, t.outstanding; END IF;
  IF (SELECT redeem_code_closed_at FROM redeem_code_table WHERE redeem_code_id = (c1->>'redeem_code_id')::uuid) IS NULL THEN RAISE EXCEPTION 'TEST not closed'; END IF;
  -- the fee share at settlement
  UPDATE pools_table SET pools_ledger_written_at = NULL WHERE pools_id = (SELECT pools_id FROM pools_table WHERE coalesce(pools_platform_kept, 0) > 0 LIMIT 1);
  UPDATE pools_table SET pools_ledger_written_at = clock_timestamp() WHERE pools_id = (SELECT pools_id FROM pools_table WHERE coalesce(pools_platform_kept, 0) > 0 AND pools_ledger_written_at IS NULL LIMIT 1);
  IF NOT EXISTS (SELECT 1 FROM credit_treasury_ledger_table WHERE kind = 'fund' AND source = 'fees') THEN RAISE EXCEPTION 'TEST no fee share'; END IF;
  -- the record cannot be changed
  BEGIN
    UPDATE credit_treasury_ledger_table SET amount = 1;
    RAISE EXCEPTION 'TEST ledger changed';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
  RAISE EXCEPTION 'DRYRUN_OK waits unbacked, released on funding, minted, entry derived, host self-funded, spend at seat, expiry returns, fee share, append-only (opening legacy %)',
    (SELECT coalesce(sum(amount), 0) FROM credit_treasury_ledger_table WHERE source = 'opening_legacy' AND kind = 'mint');
END $t$;
ROLLBACK;
