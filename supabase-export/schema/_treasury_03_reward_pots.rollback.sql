BEGIN;
DROP FUNCTION IF EXISTS public.treasury_fund(numeric, text, text, text);
DROP FUNCTION IF EXISTS public._treasury_fill(numeric, text, uuid, text);
DROP FUNCTION IF EXISTS public._treasury_post(text, numeric, text, uuid, uuid, uuid, text, text);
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
REVOKE ALL ON FUNCTION public._treasury_post(text, numeric, text, uuid, uuid, uuid, text) FROM PUBLIC, anon, authenticated;

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('credit_budget_share', '0.30', 'Share of yesterday''s income (fees kept + adverts + sponsors) that may be given out as play credit today (_treasury_02).'),
  ('credit_daily_floor', '5000', 'Least play credit that may be given out in a day, whatever yesterday''s income (_treasury_02).'),
  ('credit_unlock_ratio', '2', 'Prize money won with play credit unlocked for withdrawal by each 1 of your own money played (_treasury_02).')
ON CONFLICT (config_key) DO NOTHING;
UPDATE public.platform_config_table SET config_note = 'Unused since _treasury_02 (the full kept fee is recorded as income).'
 WHERE config_key = 'treasury_fee_share';

-- Locked prize money, per player, with its own append-only record.
CREATE TABLE IF NOT EXISTS public.credit_lock_table (
  users_id uuid PRIMARY KEY,
  locked numeric NOT NULL DEFAULT 0 CHECK (locked >= 0),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.credit_lock_ledger_table (
  credit_lock_ledger_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('lock', 'use', 'refund', 'release')),
  amount numeric NOT NULL,
  locked_after numeric NOT NULL,
  transaction_id uuid, pools_id uuid, note text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS credit_lock_ledger_user_idx ON public.credit_lock_ledger_table (users_id, created_at DESC);
DROP TRIGGER IF EXISTS credit_lock_ledger_append_only ON public.credit_lock_ledger_table;
CREATE TRIGGER credit_lock_ledger_append_only BEFORE UPDATE OR DELETE ON public.credit_lock_ledger_table
  FOR EACH ROW EXECUTE FUNCTION public._treasury_ledger_append_only();
-- How each cash entry was paid: own money first, locked money second.
CREATE TABLE IF NOT EXISTS public.credit_seat_table (
  transaction_id uuid PRIMARY KEY,
  users_id uuid NOT NULL,
  cash numeric NOT NULL,
  locked_part numeric NOT NULL DEFAULT 0,
  own_part numeric NOT NULL DEFAULT 0,
  pools_id uuid,
  settled_at timestamptz, refunded_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS credit_seat_user_idx ON public.credit_seat_table (users_id, created_at DESC);
ALTER TABLE public.credit_lock_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.credit_lock_ledger_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.credit_seat_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.credit_lock_table, public.credit_lock_ledger_table, public.credit_seat_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._credit_unlock_ratio() RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT GREATEST(coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_unlock_ratio')::numeric, 2), 0)
$f$;

-- What is locked, never more than the balance.
CREATE OR REPLACE FUNCTION public._credit_locked(p_user uuid) RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'personal' AS $f$
  -- a signed-in player reads only their own
  SELECT CASE WHEN coalesce(auth.role(), '') = 'authenticated' AND p_user IS DISTINCT FROM auth.uid() THEN 0::numeric ELSE
         GREATEST(LEAST(coalesce((SELECT locked FROM credit_lock_table WHERE users_id = p_user), 0),
                        coalesce((SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = p_user), 0)), 0) END
$f$;

CREATE OR REPLACE FUNCTION public._credit_lock_move(p_user uuid, p_delta numeric, p_kind text, p_tx uuid DEFAULT NULL, p_pool uuid DEFAULT NULL, p_note text DEFAULT NULL)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'personal' AS $f$
DECLARE v_old numeric; v_new numeric; v_bal numeric;
BEGIN
  IF p_user IS NULL OR coalesce(p_delta, 0) = 0 THEN RETURN NULL; END IF;
  INSERT INTO credit_lock_table (users_id) VALUES (p_user) ON CONFLICT (users_id) DO NOTHING;
  SELECT locked INTO v_old FROM credit_lock_table WHERE users_id = p_user FOR UPDATE;
  SELECT coalesce(users_balance_amount, 0) INTO v_bal FROM personal.users_balance_table WHERE users_id = p_user;
  v_new := GREATEST(LEAST(v_old + p_delta, coalesce(v_bal, 0)), 0);
  IF v_new = v_old THEN RETURN v_new; END IF;
  UPDATE credit_lock_table SET locked = v_new, updated_at = now() WHERE users_id = p_user;
  INSERT INTO credit_lock_ledger_table (users_id, kind, amount, locked_after, transaction_id, pools_id, note)
  VALUES (p_user, p_kind, abs(v_new - v_old), v_new, p_tx, p_pool, p_note);
  RETURN v_new;
END $f$;

-- A cash entry leaves the balance (called before the balance trigger takes it): own money first, then locked.
CREATE OR REPLACE FUNCTION public._credit_seat_open(p_user uuid, p_tx uuid, p_cash numeric)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'personal' AS $f$
DECLARE v_bal numeric; v_lock numeric; v_own numeric; v_lk numeric;
BEGIN
  IF p_user IS NULL OR p_tx IS NULL OR coalesce(p_cash, 0) <= 0 THEN RETURN; END IF;
  SELECT coalesce(users_balance_amount, 0) INTO v_bal FROM personal.users_balance_table WHERE users_id = p_user;
  v_lock := public._credit_locked(p_user);
  v_own := LEAST(p_cash, GREATEST(coalesce(v_bal, 0) - v_lock, 0));
  v_lk := LEAST(p_cash - v_own, v_lock);
  INSERT INTO credit_seat_table (transaction_id, users_id, cash, locked_part, own_part)
  VALUES (p_tx, p_user, p_cash, v_lk, v_own) ON CONFLICT (transaction_id) DO NOTHING;
  IF NOT FOUND THEN RETURN; END IF;
  IF v_lk > 0 THEN PERFORM public._credit_lock_move(p_user, -v_lk, 'use', p_tx, NULL, 'entry paid with locked prize money'); END IF;
END $f$;

-- The entry came back (left, cancelled, not filled): its locked part is locked again.
CREATE OR REPLACE FUNCTION public._credit_seat_refund(p_tx uuid)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE s credit_seat_table;
BEGIN
  UPDATE credit_seat_table SET refunded_at = now()
   WHERE transaction_id = p_tx AND settled_at IS NULL AND refunded_at IS NULL RETURNING * INTO s;
  IF FOUND AND s.locked_part > 0 THEN
    PERFORM public._credit_lock_move(s.users_id, s.locked_part, 'refund', p_tx, NULL, 'entry returned');
  END IF;
END $f$;

-- The credit share of a pool's whole pot: credit seats plus seats paid with locked money.
CREATE OR REPLACE FUNCTION public._credit_pot_share(p_pool uuid) RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH e AS (SELECT ch.challenge_price::numeric AS price FROM pools_table p JOIN challenge_table ch ON ch.challenge_id = p.challenge_id WHERE p.pools_id = p_pool),
       m AS (SELECT GREATEST(e.price - coalesce(s.cash, 0), 0) + coalesce(s.locked_part, 0) AS credit, e.price
               FROM pools_members_table pm CROSS JOIN e
               LEFT JOIN credit_seat_table s ON s.transaction_id = pm.transaction_id AND s.refunded_at IS NULL
              WHERE pm.pools_id = p_pool)
  SELECT CASE WHEN coalesce(sum(price), 0) <= 0 THEN 0 ELSE LEAST(GREATEST(sum(credit) / sum(price), 0), 1) END FROM m
$f$;

-- A seat settled (its prize, or 0, recorded): the credit share of the prize is locked; own money played unlocks.
CREATE OR REPLACE FUNCTION public._credit_seat_settle(p_user uuid, p_tx uuid, p_pool uuid, p_paid numeric, p_share numeric)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_own numeric := 0; v_add numeric; v_release numeric;
BEGIN
  IF p_tx IS NOT NULL THEN
    UPDATE credit_seat_table SET settled_at = now(), pools_id = p_pool
     WHERE transaction_id = p_tx AND settled_at IS NULL AND refunded_at IS NULL RETURNING own_part INTO v_own;
    v_own := coalesce(v_own, 0);
  END IF;
  v_add := round(GREATEST(coalesce(p_paid, 0), 0) * LEAST(GREATEST(coalesce(p_share, 0), 0), 1), 2);
  v_release := round(v_own * public._credit_unlock_ratio(), 2);
  IF v_add > 0 THEN PERFORM public._credit_lock_move(p_user, v_add, 'lock', p_tx, p_pool, 'prize won with play credit'); END IF;
  IF v_release > 0 THEN PERFORM public._credit_lock_move(p_user, -v_release, 'release', p_tx, p_pool, 'unlocked by your own play'); END IF;
END $f$;

-- Thin triggers over the functions above.
CREATE OR REPLACE FUNCTION public._credit_seat_open_trg() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  PERFORM public._credit_seat_open((SELECT users_id FROM payment_profile_table WHERE payment_profile_id = NEW.payment_profile_sender_id),
                                   NEW.transaction_id, abs(coalesce(NEW.transaction_sender_amount, 0)));
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING '_credit_seat_open_trg %: %', NEW.transaction_id, SQLERRM;  -- an entry is never refused over this record
  RETURN NEW;
END $f$;
DROP TRIGGER IF EXISTS credit_seat_open ON public.transaction_table;
CREATE TRIGGER credit_seat_open BEFORE INSERT ON public.transaction_table FOR EACH ROW
  WHEN (NEW.transaction_type = 'TransactionType.quiz' AND NEW.transaction_receiver_status = 'TransactionStatus.pending')
  EXECUTE FUNCTION public._credit_seat_open_trg();

CREATE OR REPLACE FUNCTION public._credit_seat_refund_trg() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN PERFORM public._credit_seat_refund(NEW.transaction_id); RETURN NULL; END $f$;
DROP TRIGGER IF EXISTS credit_seat_refund ON public.transaction_table;
CREATE TRIGGER credit_seat_refund AFTER UPDATE OF transaction_receiver_status ON public.transaction_table FOR EACH ROW
  WHEN (NEW.transaction_type = 'TransactionType.quiz' AND OLD.transaction_receiver_status = 'TransactionStatus.pending'
        AND NEW.transaction_receiver_status = 'TransactionStatus.failed')
  EXECUTE FUNCTION public._credit_seat_refund_trg();

CREATE OR REPLACE FUNCTION public._credit_seat_settle_trg() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  PERFORM public._credit_seat_settle(NEW.users_id, NEW.transaction_id, NEW.pools_id, NEW.pools_members_paid_amount, public._credit_pot_share(NEW.pools_id));
  RETURN NULL;
END $f$;
DROP TRIGGER IF EXISTS credit_seat_settle ON public.pools_members_table;
CREATE TRIGGER credit_seat_settle AFTER UPDATE OF pools_members_paid_amount ON public.pools_members_table FOR EACH ROW
  WHEN (OLD.pools_members_paid_amount IS NULL AND NEW.pools_members_paid_amount IS NOT NULL)
  EXECUTE FUNCTION public._credit_seat_settle_trg();

-- Every credit is usable at once; the ledger records it (no waiting, no reserve).
CREATE OR REPLACE FUNCTION public._treasury_on_credit() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NEW.redeem_code_backing IS NOT NULL THEN RETURN NEW; END IF;          -- set by the caller (tests, imports)
  IF NEW.redeem_code_source = 'ENTRY' OR NEW.redeem_code_description = 'USER CODE' THEN
    NEW.redeem_code_backing := 'derived';                                   -- split off a credit already given
    RETURN NEW;
  END IF;
  IF NEW.redeem_code_source = 'GROUP' THEN                                  -- a host's own money pays it
    PERFORM _treasury_post('fund', NEW.redeem_code_amount, 'host', NEW.redeem_code_id, NULL, NEW.users_id);
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, 'GROUP', NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'host';
    RETURN NEW;
  END IF;
  PERFORM _treasury_post('mint', NEW.redeem_code_amount, coalesce(NEW.redeem_code_source, 'VOUCHER'), NEW.redeem_code_id, NULL, NEW.users_id);
  NEW.redeem_code_backing := 'backed';
  RETURN NEW;
END $f$;

-- A pool financially closed: Academix's kept fee is recorded as income (the base of tomorrow's budget).
CREATE OR REPLACE FUNCTION public._treasury_on_settle() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF coalesce(NEW.pools_platform_kept, 0) > 0 THEN
    PERFORM _treasury_post('fund', round(NEW.pools_platform_kept, 2), 'fees', NULL, NEW.pools_id);
  END IF;
  RETURN NULL;
END $f$;

-- Daily: the unused part of expired credits is recorded (void for pre-treasury credits); spent-out credits close.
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
      CONTINUE WHEN EXISTS (SELECT 1 FROM play_credit_hold_table h JOIN redeemable_table r ON r.redeem_code_id = h.entry_code_id
                             WHERE h.source_code_id = l.code_id AND h.returned_at IS NULL AND r.redeemable_status = 'RedeemableStatus.pending');
      IF l.remaining > 0 THEN
        PERFORM _treasury_post(CASE WHEN v_backing = 'legacy' THEN 'void' ELSE 'expire' END, l.remaining, v_backing, l.code_id, NULL, u);
      END IF;
      UPDATE redeem_code_table SET redeem_code_closed_at = now() WHERE redeem_code_id = l.code_id;
      n := n + 1;
    END LOOP;
  END LOOP;
  RETURN n;
END $f$;

DROP FUNCTION IF EXISTS public._treasury_release_waiting();

-- Today's giving budget (Lagos day): share x yesterday's income (fees, adverts, sponsors), at least the floor, plus the
-- owner's top-ups today. Given = credit minted today (host-paid group rewards excluded).
CREATE OR REPLACE FUNCTION public.credit_budget_today() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_start timestamptz := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos';
        v_share numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_budget_share')::numeric, 0.30);
        v_floor numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_daily_floor')::numeric, 0);
        v_income numeric; v_owner numeric; v_given numeric; v_budget numeric;
BEGIN
  SELECT coalesce(sum(amount), 0) INTO v_income FROM credit_treasury_ledger_table
   WHERE kind = 'fund' AND source IN ('fees', 'advert', 'sponsor') AND created_at >= v_start - interval '1 day' AND created_at < v_start;
  SELECT coalesce(sum(amount), 0) INTO v_owner FROM credit_treasury_ledger_table
   WHERE kind = 'fund' AND source = 'owner' AND created_at >= v_start;
  SELECT coalesce(sum(amount), 0) INTO v_given FROM credit_treasury_ledger_table
   WHERE kind = 'mint' AND coalesce(source, '') <> 'GROUP' AND created_at >= v_start;
  v_budget := round(GREATEST(v_floor, v_share * v_income) + v_owner, 2);
  RETURN jsonb_build_object('budget', v_budget, 'given', v_given, 'left', GREATEST(v_budget - v_given, 0),
                            'income_yesterday', v_income, 'owner_today', v_owner, 'share', v_share, 'floor', v_floor);
END $f$;
CREATE OR REPLACE FUNCTION public._credit_budget_left() RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT (public.credit_budget_today()->>'left')::numeric
$f$;

-- Administrators: money in (advert, sponsor, owner), and the overview.
CREATE OR REPLACE FUNCTION public.treasury_fund(p_amount numeric, p_source text, p_note text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  IF p_source NOT IN ('advert', 'sponsor', 'owner') OR coalesce(p_amount, 0) <= 0 THEN RETURN jsonb_build_object('status', 'Treasury.bad_request'); END IF;
  PERFORM _treasury_post('fund', p_amount, p_source, NULL, NULL, auth.uid(), p_note);
  RETURN jsonb_build_object('status', 'Treasury.ok', 'today', public.credit_budget_today());
END $f$;

CREATE OR REPLACE FUNCTION public.treasury_overview(p_days int DEFAULT 30)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Treasury.ok',
    'today', public.credit_budget_today(),
    'balances', coalesce((SELECT to_jsonb(t) - 'currency' - 'waiting' FROM credit_treasury_table t WHERE currency = 'ADC'), '{}'::jsonb),
    'locked', jsonb_build_object('total', coalesce((SELECT sum(locked) FROM credit_lock_table), 0),
                                 'players', (SELECT count(*) FROM credit_lock_table WHERE locked > 0)),
    'flows', coalesce((SELECT jsonb_agg(x) FROM (SELECT kind, coalesce(source, '') AS source, sum(amount) AS amount, count(*) AS entries
                         FROM credit_treasury_ledger_table WHERE created_at > now() - make_interval(days => LEAST(GREATEST(coalesce(p_days, 30), 1), 365))
                         GROUP BY 1, 2 ORDER BY 1, 3 DESC) x), '[]'::jsonb),
    'recent', coalesce((SELECT jsonb_agg(y) FROM (SELECT created_at, kind, source, amount, note
                          FROM credit_treasury_ledger_table ORDER BY created_at DESC LIMIT 50) y), '[]'::jsonb));
END $f$;

REVOKE ALL ON FUNCTION public._credit_lock_move(uuid, numeric, text, uuid, uuid, text), public._credit_seat_open(uuid, uuid, numeric),
  public._credit_seat_refund(uuid), public._credit_seat_settle(uuid, uuid, uuid, numeric, numeric), public._credit_pot_share(uuid),
  public._credit_locked(uuid), public._credit_budget_left(), public.credit_budget_today(), public._credit_unlock_ratio() FROM PUBLIC, anon, authenticated;
-- called inside get_user_balance and reward_user, which run as the player
GRANT EXECUTE ON FUNCTION public._credit_locked(uuid), public._credit_budget_left(), public._credit_unlock_ratio() TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.treasury_fund(numeric, text, text), public.treasury_overview(int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.treasury_fund(numeric, text, text), public.treasury_overview(int) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.reward_user(p_user_id uuid, p_locale text, p_country text, p_gender text, p_age text, p_title text, p_reward_id uuid, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    result JSONB := '{"status": null, "redeem_code": null, "value": null, "transaction_id": null, "error": null, "called": "718"}';
    reward_record RECORD;
    expire_time TIMESTAMPTZ;
    redeem_code JSONB;
    transaction_details JSONB;
    receiver_profile JSONB;
    sender_profile JSONB;
    response_status TEXT;
    transaction_id_text TEXT;
    paid_amount NUMERIC;
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    -- Validate required parameters
    IF p_user_id IS NULL OR p_reward_id IS NULL THEN
        result := jsonb_set(result, '{status}', '"RewardStatus.invalid_parameters"', false);
        RETURN result;
    END IF;

    -- Step 1: Retrieve the reward
    SELECT rt.* INTO reward_record
    FROM reward_table rt
    WHERE rt.reward_id = p_reward_id;

    IF NOT FOUND THEN
        result := jsonb_set(result, '{status}', '"RewardStatus.not_found"', false);
        RETURN result;
    END IF;

    IF reward_record.reward_value <= 0 THEN 
        result := jsonb_set(result, '{status}', '"RewardStatus.in_active"', false);
        RETURN result;
    END IF;

    -- Set expiration if applicable
    IF COALESCE(reward_record.reward_expires_hour, 0) > 0 THEN 
        expire_time := NOW() + reward_record.reward_expires_hour * INTERVAL '1 hour';
    END IF;   

    -- Handle different reward types
    -- _treasury_02: play credit given out each day stays within the day's budget (30% of yesterday's income)
    IF reward_record.reward_type = 'RewardType.redeem_code'
       AND public._credit_budget_left() < COALESCE(reward_record.reward_value::numeric, 0) THEN
        result := jsonb_set(result, '{status}', '"RewardStatus.budget_spent"', false);
        RETURN result;
    END IF;

    CASE reward_record.reward_type
        WHEN 'RewardType.redeem_code' THEN 
            SELECT create_reward_redeem_code(
                   p_user_id, 
                   reward_record.reward_value,
                   p_title,
                   expire_time,
                   p_source
                   ) INTO redeem_code;
                   
            IF redeem_code IS NOT NULL THEN 
                result := jsonb_set(result, '{value}', to_jsonb(reward_record.reward_value), false);
                result := jsonb_set(result, '{redeem_code}', redeem_code, false);
                result := jsonb_set(result, '{status}', '"RewardStatus.success"', false); 
            ELSE 
                result := jsonb_set(result, '{status}', '"RewardStatus.failed"', false);        
            END IF;

        WHEN 'RewardType.academix_coin' THEN
            -- Set payment amount
            paid_amount := ABS(reward_record.reward_value);
            
            -- Get receiver profile (user)
            SELECT * INTO receiver_profile FROM create_or_get_academix_profile(p_user_id);
            
            -- Get sender profile (academix)
            SELECT * INTO sender_profile FROM create_or_get_wallet_profile(p_user_id, p_locale, p_country, p_gender, p_age);
            
            IF sender_profile IS NOT NULL AND receiver_profile IS NOT NULL THEN
                -- Make payment
                SELECT * INTO transaction_details FROM make_payment(
                    p_user_id, 
                    (sender_profile->>'payment_profile_id')::UUID,
                    (receiver_profile->>'payment_profile_id')::UUID,
                    paid_amount,
                    'TransactionType.participation',
                    p_locale,
                    p_country,
                    p_gender,
                    p_age,
                    ''
                );
                
                -- Check transaction details
                IF transaction_details IS NOT NULL THEN
                    response_status := transaction_details->>'status';
                    transaction_id_text := transaction_details->'transaction_details'->>'transaction_id';
                    
                    IF response_status = 'Payment.success' AND transaction_id_text IS NOT NULL THEN  
                        result := jsonb_set(result, '{value}', to_jsonb(reward_record.reward_value), false);
                        result := jsonb_set(result, '{status}', '"RewardStatus.success"', false);
                        result := jsonb_set(result, '{transaction_id}', to_jsonb(transaction_id_text), false);
                    ELSE 
                        result := jsonb_set(result, '{status}', '"RewardStatus.failed"', false);
                    END IF;
                ELSE   
                    result := jsonb_set(result, '{status}', '"RewardStatus.failed"', false);
                END IF;
            ELSE
                result := jsonb_set(result, '{status}', '"RewardStatus.profile_error"', false);
            END IF;
            
        ELSE
            result := jsonb_set(result, '{status}', '"RewardStatus.unknown_type"', false);
    END CASE;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"RewardStatus.error"', false);
        RETURN result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.handle_user_payment(p_user_id uuid, p_sender_profile_id uuid, p_receiver_profile_id uuid, p_amount numeric, p_type text, p_locale text, p_country text, p_gender text, p_age text, p_payment_session_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    -- Result object
    result JSONB := jsonb_build_object(
        'status', null,
        'error', null,
        'transaction_details', null,
        'transfer_profile', null,
        'transfer_method', null,
        'transfer_type', null,
        'transfer_amount', null,
        'transfer_currency', null,
        'transfer_reference', null,
        'transfer_time_out', null
    );

    -- Constants
    main_wallet CONSTANT TEXT := 'PaymentMethod.academix_coin';

    -- Profile and wallet info
    has_main_wallet BOOLEAN;
    transfer_method TEXT;
    transfer_time_out INT;
    s_user_id UUID;
    r_user_id UUID;
    s_method TEXT;
    r_method TEXT;
    s_sell_rate NUMERIC;
    s_buy_rate NUMERIC;
    s_min NUMERIC;
    s_currency TEXT;
    r_sell_rate NUMERIC;
    r_buy_rate NUMERIC;
    r_min NUMERIC;
    r_currency TEXT;

    -- SENDER
    s_details_id UUID;
    s_wallet_id UUID;
    s_wallet_identity TEXT;
    s_method_id UUID;
    s_method_identity JSONB;
    s_time_out INT;
    s_wallet_rate_type TEXT;
    s_wallet_fee NUMERIC;
    s_fee_flat NUMERIC;  -- flat floor for RateType.FUNCTION (buy/top-up)

    -- RECEIVER
    r_details_id UUID;
    r_wallet_id UUID;
    r_wallet_identity TEXT;
    r_method_id UUID;
    r_method_identity JSONB;
    r_time_out INT;
    r_wallet_rate_type TEXT;
    r_wallet_fee NUMERIC;
    r_fee_flat NUMERIC;  -- flat floor for RateType.FUNCTION (sell/withdraw)

    -- Balance
    balance_amount NUMERIC;
    referral_block TIMESTAMPTZ;
    new_balance NUMERIC;

    -- Transaction
    which_account TEXT;
    transfer_amount NUMERIC;
    transfer_currency TEXT;
    transfer_reference TEXT;
    transfer_profile JSONB;
    debit_type TEXT := 'none';
    insert_fee NUMERIC;
    insert_sender_amount NUMERIC;
    insert_receiver_amount NUMERIC;
    insert_sender_rate NUMERIC;
    insert_receiver_rate NUMERIC;
    insert_sender_status TEXT;
    insert_receiver_status TEXT;
    transaction_details JSONB;
    sender_reference TEXT;
    receiver_reference TEXT;
    sender_details JSONB;
    receiver_details JSONB;

BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    -- [1] Validate amount
    IF p_amount <= 0 THEN
        result := jsonb_set(result, '{status}', '"Payment.invalid_amount"');
        RETURN result;
    END IF;

    -- [2] Load sender/receiver data
    SELECT 
        sender_profile.users_id,
        sender_method.payment_method_checker,
        sender_wallet.payment_wallet_buy_rate,
        sender_wallet.payment_wallet_sell_rate,
        sender_wallet.payment_wallet_buy_min,
        sender_wallet.payment_wallet_currency,
        sender_profile.payment_details_id,
        sender_wallet.payment_wallet_id,
        sender_wallet.payment_wallet_identity,
        sender_wallet.payment_wallet_buy_rate_type,
        sender_wallet.payment_wallet_buy_fee,
        sender_wallet.payment_wallet_buy_fee_flat,   -- FIX: populate s_fee_flat
        sender_method.payment_method_id,
        sender_method.payment_method_identity,
        sender_method.payment_method_time_out,

        receiver_profile.users_id,
        receiver_method.payment_method_checker,
        receiver_wallet.payment_wallet_buy_rate,
        receiver_wallet.payment_wallet_sell_rate,
        receiver_wallet.payment_wallet_buy_min,
        receiver_wallet.payment_wallet_currency,
        receiver_profile.payment_details_id,
        receiver_wallet.payment_wallet_id,
        receiver_wallet.payment_wallet_identity,
        receiver_wallet.payment_wallet_sell_rate_type,
        receiver_wallet.payment_wallet_sell_fee,
        receiver_wallet.payment_wallet_sell_fee_flat,  -- FIX: populate r_fee_flat
        receiver_method.payment_method_id,
        receiver_method.payment_method_identity,
        receiver_method.payment_method_time_out

    INTO
        -- sender
        s_user_id, s_method, s_buy_rate, s_sell_rate, s_min, s_currency,
        s_details_id, s_wallet_id, s_wallet_identity, s_wallet_rate_type, s_wallet_fee, s_fee_flat,
        s_method_id, s_method_identity, s_time_out,

        -- receiver
        r_user_id, r_method, r_buy_rate, r_sell_rate, r_min, r_currency,
        r_details_id, r_wallet_id, r_wallet_identity, r_wallet_rate_type, r_wallet_fee, r_fee_flat,
        r_method_id, r_method_identity, r_time_out

    FROM 
        payment_profile_table sender_profile
        LEFT JOIN payment_method_table sender_method 
            ON sender_method.payment_method_id = sender_profile.payment_method_id
        LEFT JOIN payment_wallet_table sender_wallet
            ON sender_wallet.payment_wallet_id = sender_method.payment_wallet_id,
        payment_profile_table receiver_profile
        LEFT JOIN payment_method_table receiver_method
            ON receiver_method.payment_method_id = receiver_profile.payment_method_id
        LEFT JOIN payment_wallet_table receiver_wallet
            ON receiver_wallet.payment_wallet_id = receiver_method.payment_wallet_id
    WHERE
        sender_profile.payment_profile_id = p_sender_profile_id
        AND receiver_profile.payment_profile_id = p_receiver_profile_id;

    IF NOT FOUND THEN
        result := jsonb_set(result, '{status}', '"Payment.profile_not_found"');
        RETURN result;
    END IF;

    -- [3] Access control
    IF r_user_id <> p_user_id AND s_user_id <> p_user_id THEN
        result := jsonb_set(result, '{status}', '"Payment.not_allowed"');
        RETURN result;
    END IF;

    -- [4] Validate wallet fields
    IF s_currency IS NULL OR r_currency IS NULL OR s_buy_rate IS NULL OR r_buy_rate IS NULL THEN
        result := jsonb_set(result, '{status}', '"Payment.incomplete_wallet_data"');
        RETURN result;
    END IF;

    -- [6] Get balance
    SELECT COALESCE(users_balance_amount, 0.0), users_balance_referral_block
    INTO balance_amount, referral_block
    FROM personal.users_balance_table
    WHERE users_id = p_user_id
    FOR UPDATE;

    -- [7] Transaction logic
    has_main_wallet := (s_method = main_wallet AND r_method = main_wallet);
    CASE p_type
        WHEN 'TransactionType.quiz' THEN
            IF s_user_id = p_user_id AND has_main_wallet = TRUE THEN 
                new_balance := balance_amount - p_amount;
                insert_sender_amount := -p_amount;
                insert_receiver_amount := p_amount;
                insert_sender_rate := 1.0;
                insert_receiver_rate := 1.0;
                insert_fee := 0.0;
                transfer_amount := p_amount;
                insert_sender_status := 'TransactionStatus.success';
                insert_receiver_status := 'TransactionStatus.pending';
                debit_type := 'normal';
                which_account := 'sender';
                transfer_method := s_method;
                transfer_time_out := s_time_out;
            END IF;

        WHEN 'TransactionType.participation' THEN
            IF r_user_id = p_user_id AND has_main_wallet = TRUE THEN 
                new_balance := balance_amount + p_amount;
                insert_sender_amount := -p_amount;
                insert_receiver_amount := p_amount;
                insert_sender_rate := 1.0;
                insert_receiver_rate := 1.0;
                insert_fee := 0.0;
                transfer_amount := p_amount;
                insert_sender_status := 'TransactionStatus.success';
                insert_receiver_status := 'TransactionStatus.success';
                which_account := 'receiver';
                transfer_method := r_method;
                transfer_time_out := r_time_out;
            END IF;

        WHEN 'TransactionType.top_up' THEN
            IF s_user_id = p_user_id AND s_details_id IS NOT NULL AND has_main_wallet = FALSE AND r_method = main_wallet THEN
                -- FIX: pass s_fee_flat so RateType.FUNCTION is evaluated correctly
                insert_fee := calculate_amount_with_fee(p_amount, s_wallet_rate_type, s_wallet_fee, s_fee_flat);
                new_balance := balance_amount + (s_buy_rate * p_amount);
                insert_sender_amount := p_amount;
                transfer_amount := p_amount + insert_fee;
                insert_receiver_amount := (s_buy_rate * p_amount);
                insert_sender_rate := s_buy_rate;
                insert_receiver_rate := r_buy_rate;
                insert_sender_status := 'TransactionStatus.pending';
                insert_receiver_status := 'TransactionStatus.pending';
                which_account := 'sender';
                transfer_method := s_method;
                transfer_time_out := s_time_out;
            END IF;


        WHEN 'TransactionType.buy_in' THEN
            IF s_user_id = p_user_id AND s_details_id IS NOT NULL AND has_main_wallet = FALSE AND r_method = main_wallet THEN
                -- FIX: pass s_fee_flat so RateType.FUNCTION is evaluated correctly
                insert_fee := calculate_amount_with_fee(p_amount, s_wallet_rate_type, s_wallet_fee, s_fee_flat);
                new_balance := balance_amount + (s_buy_rate * p_amount);
                insert_sender_amount := p_amount;
                transfer_amount := p_amount + insert_fee;
                insert_receiver_amount := (s_buy_rate * p_amount);
                insert_sender_rate := s_buy_rate;
                insert_receiver_rate := r_buy_rate;
                insert_sender_status := 'TransactionStatus.pending';
                insert_receiver_status := 'TransactionStatus.pending';
                which_account := 'sender';
                transfer_method := s_method;
                transfer_time_out := s_time_out;
            END IF;

        WHEN 'TransactionType.withdraw' THEN
            IF r_user_id = p_user_id AND r_details_id IS NOT NULL AND has_main_wallet = FALSE AND s_method = main_wallet THEN
                -- FIX: pass r_fee_flat so RateType.FUNCTION is evaluated correctly
                insert_fee := calculate_amount_with_fee(p_amount, r_wallet_rate_type, r_wallet_fee, r_fee_flat) * r_sell_rate;
                new_balance := balance_amount - (r_sell_rate * p_amount) - insert_fee;
                insert_sender_amount := ((r_sell_rate * p_amount)) * -1;
                insert_receiver_amount := p_amount;
                transfer_amount := p_amount;
                insert_sender_rate := r_sell_rate;
                insert_receiver_rate := s_sell_rate;
                insert_sender_status := 'TransactionStatus.pending';
                insert_receiver_status := 'TransactionStatus.pending';
                debit_type := 'risk';
                which_account := 'receiver';
                transfer_method := r_method;
                transfer_time_out := r_time_out;
            END IF;

        ELSE
            result := jsonb_set(result, '{status}', '"Payment.invalid_transaction_type"');
            RETURN result;
    END CASE;

    -- [8] Balance checks
    IF (debit_type = 'normal' OR debit_type = 'risk') AND new_balance < 0 THEN
        result := jsonb_set(result, '{status}', '"Payment.insufficient_balance"');
        RETURN result;
    END IF;

    -- _treasury_02: prize money won with play credit unlocks as you play your own money; until then it plays, not withdraws
    IF p_type = 'TransactionType.withdraw' AND debit_type = 'risk'
       AND (balance_amount - new_balance) > balance_amount - public._credit_locked(p_user_id) THEN
        result := jsonb_set(result, '{status}', '"Payment.credit_locked"');
        result := result || jsonb_build_object('withdrawable', GREATEST(balance_amount - public._credit_locked(p_user_id), 0));
        RETURN result;
    END IF;

    IF debit_type = 'risk' AND referral_block IS NOT NULL 
    -- AND referral_block >= NOW() 
    THEN 
        result := jsonb_set(result, '{status}', '"Payment.temporary_block"');
        RETURN result;
    END IF;

    -- [9] Execute transaction
    IF insert_sender_amount IS NOT NULL AND insert_receiver_amount IS NOT NULL AND insert_fee IS NOT NULL
       AND insert_sender_rate > 0 AND insert_receiver_rate > 0 AND transfer_amount > 0 THEN

        -- GET DETAILS
        -- Sender
        SELECT to_jsonb(payment_details_table) - 'payment_details_id' 
        INTO sender_details
        FROM payment_details_table     
        WHERE payment_details_id = s_details_id;

        -- Receiver
        SELECT to_jsonb(payment_details_table) - 'payment_details_id' 
        INTO receiver_details
        FROM payment_details_table     
        WHERE payment_details_id = r_details_id;

        INSERT INTO transaction_table (
            transaction_sender_amount,
            transaction_receiver_amount,
            transaction_sender_status,
            transaction_receiver_status,
            transaction_sender_rate,
            transaction_receiver_rate,
            transaction_fee,
            transaction_type,
            payment_profile_sender_id,
            payment_profile_receiver_id,
            users_balance_old_amount,
            users_balance_new_amount
        ) VALUES (
            insert_sender_amount,
            insert_receiver_amount,
            insert_sender_status,
            insert_receiver_status,
            insert_sender_rate,
            insert_receiver_rate,
            insert_fee,
            p_type,
            p_sender_profile_id,
            p_receiver_profile_id,
            balance_amount,
            new_balance
        )
        RETURNING jsonb_build_object(
            'transaction_id', transaction_id,
            'transaction_created_at', transaction_created_at,
            'transaction_sender_amount', transaction_sender_amount,
            'transaction_receiver_amount', transaction_receiver_amount,
            'transaction_sender_rate', transaction_sender_rate,
            'transaction_receiver_rate', transaction_receiver_rate,
            'transaction_fee', transaction_fee,
            'transaction_type', transaction_type,
            'transaction_sender_status', transaction_sender_status,
            'transaction_receiver_status', transaction_receiver_status,
            'transaction_sender_reference', transaction_sender_reference,
            'payment_profile_sender_details', jsonb_build_object(
                'users_details', jsonb_build_object(
                    'users_id', s_user_id,
                    'users_names', (
                        SELECT COALESCE(sut.users_names, (SELECT translation FROM translate(s_method_identity, p_locale)))
                        FROM users_table sut
                        WHERE sut.users_id = s_user_id
                    ),
                    'payment_details', sender_details
                ),
                'payment_wallet_details', jsonb_build_object(
                    'payment_wallet_id', s_wallet_id,
                    'payment_wallet_currency', s_currency,
                    'payment_wallet_identity', s_wallet_identity
                ),
                'payment_method_details', jsonb_build_object(
                    'payment_method_id', s_method_id,
                    'payment_method_checker', s_method,
                    'payment_method_identity', (SELECT translation FROM translate(s_method_identity, p_locale))
                )
            ),
            'payment_profile_receiver_details', jsonb_build_object(
                'users_details', jsonb_build_object(
                    'users_id', r_user_id,
                    'users_names', (
                        SELECT COALESCE(rut.users_names, (SELECT translation FROM translate(r_method_identity, p_locale)))
                        FROM users_table rut
                        WHERE rut.users_id = r_user_id
                    ),
                    'payment_details', receiver_details
                ),
                'payment_wallet_details', jsonb_build_object(
                    'payment_wallet_id', r_wallet_id,
                    'payment_wallet_currency', r_currency,
                    'payment_wallet_identity', r_wallet_identity
                ),
                'payment_method_details', jsonb_build_object(
                    'payment_method_id', r_method_id,
                    'payment_method_checker', r_method,
                    'payment_method_identity', (SELECT translation FROM translate(r_method_identity, p_locale))
                )
            ),
            'sort_created_id', sort_created_id,
            'pools_id', null
        ), transaction_sender_reference, transaction_receiver_reference
        INTO transaction_details, sender_reference, receiver_reference;

        IF transaction_details IS NOT NULL THEN

            IF which_account = 'sender' THEN 
                transfer_currency := s_currency;
                transfer_reference := sender_reference;
                transfer_profile := sender_details;
            ELSIF which_account = 'receiver' THEN
                transfer_currency := r_currency;
                transfer_reference := receiver_reference;
                transfer_profile := receiver_details;
            ELSE 
                transfer_currency := NULL;
                transfer_reference := NULL;
                transfer_profile := NULL;
            END IF;

            IF transfer_profile IS NOT NULL THEN
                result := jsonb_set(result, '{transfer_profile}', to_jsonb(transfer_profile));
            END IF;

            IF transfer_reference IS NOT NULL THEN
                result := jsonb_set(result, '{transfer_reference}', to_jsonb(transfer_reference));
            END IF;

            IF transfer_currency IS NOT NULL THEN
                result := jsonb_set(result, '{transfer_currency}', to_jsonb(transfer_currency));
            END IF;

            result := jsonb_set(result, '{transfer_amount}', to_jsonb(transfer_amount));
            result := jsonb_set(result, '{transfer_type}', to_jsonb(p_type));
            result := jsonb_set(result, '{transfer_time_out}', to_jsonb(transfer_time_out));
            result := jsonb_set(result, '{transfer_method}', to_jsonb(transfer_method));
            result := jsonb_set(result, '{transaction_details}', transaction_details);
            result := jsonb_set(result, '{status}', '"Payment.success"');
        ELSE
            result := jsonb_set(result, '{status}', '"Payment.error"');
        END IF;
    ELSE
        result := jsonb_set(result, '{status}', '"Payment.process_cancelled"');
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Payment Error: %', SQLERRM;
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM));
        result := jsonb_set(result, '{status}', '"Payment.failed"');
        RETURN result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.get_user_balance(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE 
    p_user_id uuid := auth.uid();
    result JSONB;
BEGIN


    -- Attempt to retrieve the user's balance information
    SELECT jsonb_build_object(
           'users_id', ubt.users_id,
           'users_balance_amount', ubt.users_balance_amount,
           'users_balance_updated_at', ubt.users_balance_updated_at,
           -- _treasury_02: prize money won with play credit, still locked for withdrawal
           'users_balance_locked', public._credit_locked(ubt.users_id),
           'users_balance_withdrawable', GREATEST(ubt.users_balance_amount - public._credit_locked(ubt.users_id), 0),
           'credit_unlock_ratio', public._credit_unlock_ratio()
    ) INTO result 
    FROM personal.users_balance_table ubt
    WHERE ubt.users_id = p_user_id;

    RETURN result;
    
END;
$function$;
CREATE OR REPLACE FUNCTION public.claim_user_streaks(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result                 JSONB := '{"status": null, "daily_streaks_details": null, "error": null, "called": "3118"}';
    streaks_details        JSONB;
    today_date             DATE        := CURRENT_DATE;
    yesterday_date         DATE        := CURRENT_DATE - INTERVAL '1 day';
    last_streak_date       DATE;
    last_streak_count      INT;
    streak_reached         BOOLEAN;
    current_streak_count   INT         := 1;
    existing_today_record  BOOLEAN     := FALSE;
    reward_data            JSONB;
    expire_time            TIMESTAMPTZ;

    -- Role-driven streak config
    v_paid_amount          NUMERIC;
    v_max_duration         INT;
    v_reward_expires_hour  INT;
BEGIN
    -- _results_06: runs as owner now, so it checks the caller itself (row security no longer does).
    IF auth.uid() IS NULL OR public.is_guest() THEN
        RAISE EXCEPTION 'not_authorized: sign in to claim rewards' USING errcode = '42501';
    END IF;


    -- ── Fetch role-driven streak config for this user ────────────────────────
    SELECT
        rt.roles_streak_amount,
        rt.roles_streak_duration,
        rt.roles_streak_expires
    INTO
        v_paid_amount,
        v_max_duration,
        v_reward_expires_hour
    FROM   public.users_table  ut
    JOIN   public.roles_table  rt ON rt.roles_id = ut.roles_id
    WHERE  ut.users_id = p_user_id;

    -- Fallback if user/role not found
    IF v_max_duration IS NULL THEN
        v_paid_amount         := 0;
        v_max_duration        := 30;
        v_reward_expires_hour := 24;
    END IF;

    -- ── Check if today's record already exists ───────────────────────────────
    SELECT EXISTS(
        SELECT 1 FROM public.daily_streaks_table
        WHERE  users_id    = p_user_id
          AND  streak_date = today_date
    ) INTO existing_today_record;

    -- ── Get most recent streak before today ──────────────────────────────────
    SELECT streak_date, daily_streaks_count
    INTO   last_streak_date, last_streak_count
    FROM   public.daily_streaks_table
    WHERE  users_id    = p_user_id
      AND  streak_date < today_date
      AND  streak_date >= CURRENT_DATE - v_max_duration * INTERVAL '1 day'
    ORDER  BY streak_date DESC
    LIMIT  1;

    IF NOT existing_today_record THEN

        -- ── Calculate streak count ───────────────────────────────────────────
        IF last_streak_date IS NOT NULL THEN
            IF last_streak_date = yesterday_date THEN
                SELECT daily_streaks_reached INTO streak_reached
                FROM   public.daily_streaks_table
                WHERE  users_id    = p_user_id
                  AND  streak_date = yesterday_date;

                -- If yesterday already hit max, reset to 1
                current_streak_count := CASE WHEN streak_reached THEN 1
                                             ELSE last_streak_count + 1 END;
            ELSE
                -- Missed a day — reset
                current_streak_count := 1;
            END IF;
        ELSE
            current_streak_count := 1;
        END IF;

        -- ── Insert today's record ────────────────────────────────────────────
        INSERT INTO public.daily_streaks_table (
            users_id,
            daily_streaks_count,
            daily_streaks_reached,
            streak_date,
            daily_streaks_created_at,
            daily_streaks_awarded
        ) VALUES (
            p_user_id,
            current_streak_count,
            current_streak_count = v_max_duration,
            today_date,
            now()::TEXT,
            CASE WHEN current_streak_count = v_max_duration THEN v_paid_amount ELSE 0.0 END
        )
        RETURNING jsonb_build_object(
            'daily_streaks_count',       current_streak_count,
            'daily_streaks_max',         v_max_duration,
            'daily_streaks_date_number', EXTRACT(DOW FROM CURRENT_TIMESTAMP)::INT + 1,
            'daily_streaks_created_at',  now(),
            'daily_streaks_date',        to_char(today_date, 'YYYY-MM-DD'),
            'daily_streaks_status',      'today',
            'daily_streaks_reached',     current_streak_count = v_max_duration,
            'daily_streaks_awarded',     CASE WHEN current_streak_count = v_max_duration THEN v_paid_amount ELSE 0.0 END,
            'redeem_code_details', jsonb_build_object(
                'redeem_code_id',      NULL,
                'redeem_code_value',   NULL,
                'redeem_code_expires', NULL
            )
        ) INTO streaks_details;

        -- ── Issue redeem code if max streak reached ──────────────────────────
        IF current_streak_count = v_max_duration AND v_paid_amount > 0 THEN
            expire_time := NOW() + v_reward_expires_hour * INTERVAL '1 hour';

            SELECT create_reward_redeem_code(
                p_user_id,
                v_paid_amount,
                'STREAK',
                expire_time,
                'STREAK'
            ) INTO reward_data;

            IF (reward_data->>'redeem_code_id')::UUID IS NOT NULL THEN
                UPDATE public.daily_streaks_table
                SET    daily_streaks_rewarded = TRUE,
                       redeem_code_id         = (reward_data->>'redeem_code_id')::UUID
                WHERE  users_id    = p_user_id
                  AND  streak_date = today_date;

                streaks_details := jsonb_set(streaks_details, '{redeem_code_details}', reward_data::JSONB);
            END IF;
        END IF;

        result := jsonb_set(result, '{daily_streaks_details}', streaks_details, false);
        result := jsonb_set(result, '{status}', '"StreaksReward.success"', false);

    ELSE
        -- ── Return existing today record ─────────────────────────────────────
        SELECT jsonb_build_object(
            'daily_streaks_count',       daily_streaks_count,
            'daily_streaks_max',         v_max_duration,
            'daily_streaks_date_number', EXTRACT(DOW FROM CURRENT_TIMESTAMP)::INT + 1,
            'daily_streaks_created_at',  daily_streaks_created_at,
            'daily_streaks_date',        to_char(today_date, 'YYYY-MM-DD'),
            'daily_streaks_status',      'today',
            'daily_streaks_reached',     daily_streaks_reached,
            'daily_streaks_awarded',     daily_streaks_awarded,
            'redeem_code_details', COALESCE(
                (
                    SELECT jsonb_build_object(
                        'redeem_code_id',      rct.redeem_code_id,
                        'redeem_code_value',   rct.redeem_code_value,
                        'redeem_code_expires', rct.redeem_code_expires
                    )
                    FROM redeem_code_table rct
                    WHERE rct.redeem_code_id = dst.redeem_code_id
                ),
                jsonb_build_object(
                    'redeem_code_id',      NULL,
                    'redeem_code_value',   NULL,
                    'redeem_code_expires', NULL
                )
            )
        ) INTO streaks_details
        FROM public.daily_streaks_table dst
        WHERE users_id    = p_user_id
          AND streak_date = today_date;

        result := jsonb_set(result, '{daily_streaks_details}', streaks_details, false);
        result := jsonb_set(result, '{status}', '"StreaksReward.existing"', false);
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"StreaksReward.error"', false);
        RETURN result;
END;
$function$;
CREATE OR REPLACE FUNCTION public._play_credit(p_user uuid, p_amount numeric, p_title text, p_expires timestamp with time zone, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_out jsonb; v_try int := 0;
BEGIN
  LOOP
    BEGIN
      INSERT INTO public.redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id,
                                            redeem_code_visible, redeem_code_expires, redeem_code_source)
      VALUES (upper(left(p_title, 7)) || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 9)), p_amount, p_title, p_user,
              FALSE, p_expires, p_source)
      RETURNING jsonb_build_object('redeem_code_id', redeem_code_id, 'redeem_code_value', redeem_code_value, 'redeem_code_expires', redeem_code_expires)
      INTO v_out;
      RETURN v_out;
    EXCEPTION WHEN unique_violation THEN
      v_try := v_try + 1;
      IF v_try > 5 THEN RAISE; END IF;
    END;
  END LOOP;
END;
$function$;
CREATE OR REPLACE FUNCTION public._invite_credit(p_user uuid, p_amount numeric, p_title text, p_expires timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_out jsonb; v_try int := 0;
BEGIN
  LOOP
    BEGIN
      INSERT INTO public.redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id,
                                            redeem_code_visible, redeem_code_expires, redeem_code_source)
      VALUES (upper(left(p_title, 7)) || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 9)), p_amount, p_title, p_user,
              FALSE, p_expires, 'REFERRAL')
      RETURNING jsonb_build_object('redeem_code_id', redeem_code_id, 'redeem_code_value', redeem_code_value, 'redeem_code_expires', redeem_code_expires)
      INTO v_out;
      RETURN v_out;
    EXCEPTION WHEN unique_violation THEN
      v_try := v_try + 1;
      IF v_try > 5 THEN RAISE; END IF;
    END;
  END LOOP;
END;
$function$;
CREATE OR REPLACE FUNCTION public.apply_level_credit(p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  v_rules jsonb := public._level_credit_rules();
  v_per   numeric := (public._level_credit_rules()->>'per_level')::numeric;
  v_level int;
  v_last  int;
  v_code  jsonb;
  v_n     int := 0;
BEGIN
  IF p_user IS NULL OR v_per <= 0 THEN
    RETURN 0;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('level_credit:' || p_user::text));
  v_level := public._user_level(p_user);
  SELECT COALESCE(MAX(level), 1) INTO v_last FROM level_credit_table WHERE users_id = p_user;
  FOR l IN (v_last + 1)..v_level LOOP
    v_code := public._play_credit(p_user, l * v_per, 'LEVEL', now() + (v_rules->>'days')::int * INTERVAL '1 day', 'LEVEL');
    INSERT INTO level_credit_table (users_id, level, amount, redeem_code_id)
    VALUES (p_user, l, l * v_per, (v_code->>'redeem_code_id')::uuid);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$function$;

DROP FUNCTION IF EXISTS public._credit_pot_left(text); DROP FUNCTION IF EXISTS public._credit_pot_of(text, text);
DROP TABLE IF EXISTS public.credit_pot_table;
DROP FUNCTION IF EXISTS public.income_spend(text, numeric, text); DROP FUNCTION IF EXISTS public._income_post(text, text, numeric, text, uuid, uuid, text);
DROP TABLE IF EXISTS public.income_ledger_table; DROP TABLE IF EXISTS public.income_envelope_table;
DELETE FROM public.platform_config_table WHERE config_key IN ('income_map', 'credit_pot_split', 'credit_advert_cut');
COMMIT;
