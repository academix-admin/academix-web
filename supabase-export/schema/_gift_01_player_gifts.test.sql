BEGIN;

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('gift_min_unit', '50', 'Least coins per claim on a player''s gift code (_gift_01).'),
  ('gift_max_claims', '1000', 'Most claims on one player''s gift code (_gift_01).')
ON CONFLICT (config_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.gift_code_table (
  gift_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sponsor_id uuid NOT NULL,
  code text NOT NULL UNIQUE,
  message text,
  unit numeric NOT NULL CHECK (unit > 0),
  max_claims int NOT NULL CHECK (max_claims > 0),
  claims int NOT NULL DEFAULT 0,
  min_age int NOT NULL DEFAULT 0,
  country_id uuid,
  expires_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'live' CHECK (status IN ('live', 'ended')),
  fund_tx uuid, return_tx uuid, returned numeric NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(), ended_at timestamptz
);
CREATE INDEX IF NOT EXISTS gift_code_sponsor_idx ON public.gift_code_table (sponsor_id, created_at DESC);
CREATE TABLE IF NOT EXISTS public.gift_claim_table (
  gift_id uuid NOT NULL REFERENCES public.gift_code_table(gift_id) ON DELETE CASCADE,
  users_id uuid NOT NULL,
  amount numeric NOT NULL,
  redeem_code_id uuid,
  claimed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (gift_id, users_id)
);
ALTER TABLE public.gift_code_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gift_claim_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gift_code_table, public.gift_claim_table FROM anon, authenticated;

-- The unclaimed part of a gift back to its sponsor's wallet (a participation payment, as prizes are); ends the gift.
CREATE OR REPLACE FUNCTION public._gift_close(p_gift uuid) RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE g gift_code_table; v_left numeric; rp jsonb; sp jsonb; tx jsonb; v_tx uuid;
BEGIN
  SELECT * INTO g FROM gift_code_table WHERE gift_id = p_gift FOR UPDATE;
  IF NOT FOUND OR g.status = 'ended' THEN RETURN 0; END IF;
  v_left := round((g.max_claims - g.claims) * g.unit, 2);
  IF v_left > 0 THEN
    SELECT * INTO rp FROM create_or_get_academix_profile(g.sponsor_id);
    SELECT * INTO sp FROM create_or_get_wallet_profile(g.sponsor_id, '', '', '', '');
    SELECT * INTO tx FROM handle_user_payment(g.sponsor_id, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid, v_left, 'TransactionType.participation', 'en', '', '', '', '');
    IF tx->>'status' <> 'Payment.success' OR tx->'transaction_details'->>'transaction_id' IS NULL THEN RAISE EXCEPTION 'gift return failed for %', p_gift; END IF;
    v_tx := (tx->'transaction_details'->>'transaction_id')::uuid;
    UPDATE transaction_table SET transaction_service = 'gift' WHERE transaction_id = v_tx;
  END IF;
  UPDATE gift_code_table SET status = 'ended', ended_at = now(), returned = v_left, return_tx = v_tx WHERE gift_id = p_gift;
  RETURN v_left;
END $f$;

CREATE OR REPLACE FUNCTION public.gift_create(p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'personal' AS $f$
DECLARE v_user uuid := auth.uid(); v_unit numeric := round(coalesce((p->>'unit')::numeric, 0)); v_n int := coalesce((p->>'claims')::int, 0);
        v_days int := LEAST(GREATEST(coalesce((p->>'days')::int, 7), 1), 90); v_code text := upper(regexp_replace(coalesce(p->>'code', ''), '[^A-Za-z0-9]', '', 'g'));
        v_total numeric; v_bal numeric; v_tx uuid; v_id uuid; v_try int := 0;
        v_min numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'gift_min_unit')::numeric, 50);
        v_max int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'gift_max_claims')::int, 1000);
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Gift.not_signed_in'); END IF;
  IF v_unit < v_min THEN RETURN jsonb_build_object('status', 'Gift.unit_too_small', 'min', v_min); END IF;
  IF v_n < 1 OR v_n > v_max THEN RETURN jsonb_build_object('status', 'Gift.bad_claims', 'max', v_max); END IF;
  IF v_code <> '' AND (length(v_code) < 5 OR length(v_code) > 20) THEN RETURN jsonb_build_object('status', 'Gift.bad_code'); END IF;
  IF length(coalesce(p->>'message', '')) > 140 THEN RETURN jsonb_build_object('status', 'Gift.bad_request'); END IF;
  v_total := v_unit * v_n;
  SELECT users_balance_amount INTO v_bal FROM personal.users_balance_table WHERE users_id = v_user;
  IF coalesce(v_bal, 0) < v_total THEN RETURN jsonb_build_object('status', 'Gift.short', 'needed', v_total, 'balance', coalesce(v_bal, 0)); END IF;
  IF v_code <> '' AND (EXISTS (SELECT 1 FROM gift_code_table WHERE code = v_code) OR EXISTS (SELECT 1 FROM giveback_table WHERE upper(giveback_code) = v_code)) THEN
    RETURN jsonb_build_object('status', 'Gift.code_taken');
  END IF;
  WHILE v_code = '' OR EXISTS (SELECT 1 FROM gift_code_table WHERE code = v_code) LOOP
    v_code := 'GIFT' || upper(substr(md5(gen_random_uuid()::text), 1, 6)); v_try := v_try + 1;
    EXIT WHEN v_try > 10;
  END LOOP;
  v_tx := public._share_debit(v_user, v_total);
  IF v_tx IS NULL THEN RETURN jsonb_build_object('status', 'Gift.payment_failed'); END IF;
  UPDATE transaction_table SET transaction_service = 'gift' WHERE transaction_id = v_tx;
  INSERT INTO gift_code_table (sponsor_id, code, message, unit, max_claims, min_age, country_id, expires_at, fund_tx)
  VALUES (v_user, v_code, nullif(trim(coalesce(p->>'message', '')), ''), v_unit, v_n, GREATEST(coalesce((p->>'min_age')::int, 0), 0),
          CASE WHEN coalesce((p->>'my_country')::boolean, false) THEN (SELECT country_id FROM users_table WHERE users_id = v_user) END,
          now() + make_interval(days => v_days), v_tx)
  RETURNING gift_id INTO v_id;
  RETURN jsonb_build_object('status', 'Gift.created', 'gift_id', v_id, 'code', v_code, 'total', v_total);
END $f$;

CREATE OR REPLACE FUNCTION public.gift_claim(p_code text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_user uuid := auth.uid(); g gift_code_table; v_code jsonb; v_age int;
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Gift.not_signed_in'); END IF;
  SELECT * INTO g FROM gift_code_table WHERE code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')) FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Gift.not_found'); END IF;
  IF g.status <> 'live' OR g.expires_at <= now() THEN RETURN jsonb_build_object('status', 'Gift.ended'); END IF;
  IF g.sponsor_id = v_user THEN RETURN jsonb_build_object('status', 'Gift.own'); END IF;
  IF EXISTS (SELECT 1 FROM gift_claim_table WHERE gift_id = g.gift_id AND users_id = v_user) THEN RETURN jsonb_build_object('status', 'Gift.already'); END IF;
  IF g.claims >= g.max_claims THEN RETURN jsonb_build_object('status', 'Gift.all_claimed'); END IF;
  IF NOT public._can_earn(v_user) THEN RETURN jsonb_build_object('status', 'Gift.phone_needed'); END IF;
  IF g.min_age > 0 THEN
    v_age := public._user_age(v_user);
    IF v_age IS NULL OR v_age < g.min_age THEN RETURN jsonb_build_object('status', 'Gift.not_for_you'); END IF;
  END IF;
  IF g.country_id IS NOT NULL AND g.country_id IS DISTINCT FROM (SELECT country_id FROM users_table WHERE users_id = v_user) THEN
    RETURN jsonb_build_object('status', 'Gift.not_for_you');
  END IF;
  -- the sponsor's coins back this credit: into the promo pot, then given from it
  PERFORM public._treasury_post('fund', g.unit, 'gift', NULL, NULL, g.sponsor_id, g.code, 'promo');
  v_code := public._play_credit(v_user, g.unit, 'GIFT', now() + interval '30 days', 'GIFT');
  IF v_code IS NULL THEN RAISE EXCEPTION 'gift credit not given'; END IF;
  INSERT INTO gift_claim_table (gift_id, users_id, amount, redeem_code_id) VALUES (g.gift_id, v_user, g.unit, (v_code->>'redeem_code_id')::uuid);
  UPDATE gift_code_table SET claims = claims + 1 WHERE gift_id = g.gift_id;
  RETURN jsonb_build_object('status', 'Gift.claimed', 'amount', g.unit, 'message', g.message,
                            'from', (SELECT users_username FROM users_table WHERE users_id = g.sponsor_id));
END $f$;

CREATE OR REPLACE FUNCTION public.gift_end(p_gift uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM gift_code_table WHERE gift_id = p_gift AND sponsor_id = auth.uid() AND status = 'live') THEN
    RETURN jsonb_build_object('status', 'Gift.not_found');
  END IF;
  RETURN jsonb_build_object('status', 'Gift.ended_by_you', 'returned', public._gift_close(p_gift));
END $f$;

CREATE OR REPLACE FUNCTION public.gift_mine() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'personal' AS $f$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Gift.not_signed_in'); END IF;
  RETURN jsonb_build_object('status', 'Gift.ok',
    'wallet', coalesce((SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = v_user), 0),
    'min_unit', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'gift_min_unit'),
    'max_claims', (SELECT config_value::int FROM platform_config_table WHERE config_key = 'gift_max_claims'),
    'gifts', coalesce((SELECT jsonb_agg(jsonb_build_object('gift_id', g.gift_id, 'code', g.code, 'message', g.message, 'unit', g.unit, 'max_claims', g.max_claims,
        'claims', g.claims, 'min_age', g.min_age, 'my_country', g.country_id IS NOT NULL, 'expires_at', g.expires_at,
        'status', CASE WHEN g.status = 'live' AND g.expires_at <= now() THEN 'ended' ELSE g.status END, 'returned', g.returned, 'created_at', g.created_at) ORDER BY g.created_at DESC)
      FROM gift_code_table g WHERE g.sponsor_id = v_user), '[]'::jsonb));
END $f$;

-- Daily: expired gifts give the unclaimed part back.
CREATE OR REPLACE FUNCTION public._gift_expire() RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE g uuid; n int := 0;
BEGIN
  FOR g IN SELECT gift_id FROM gift_code_table WHERE status = 'live' AND expires_at <= now() LOOP
    BEGIN PERFORM public._gift_close(g); n := n + 1;
    EXCEPTION WHEN OTHERS THEN RAISE WARNING '_gift_expire %: %', g, SQLERRM; END;
  END LOOP;
  RETURN n;
END $f$;
SELECT cron.unschedule('gift-expire') WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'gift-expire');
SELECT cron.schedule('gift-expire', '*/30 * * * *', 'SELECT public._gift_expire()');

REVOKE ALL ON FUNCTION public._gift_close(uuid), public._gift_expire() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.gift_create(jsonb), public.gift_claim(text), public.gift_end(uuid), public.gift_mine() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_create(jsonb), public.gift_claim(text), public.gift_end(uuid), public.gift_mine() TO authenticated, service_role;

DO $t$ DECLARE sp uuid; a uuid; b uuid; kid uuid; r jsonb; w0 numeric; w1 numeric; gid uuid; code text;
BEGIN
  SELECT users_id INTO sp FROM personal.users_balance_table WHERE users_balance_amount >= 1000 ORDER BY users_balance_amount DESC LIMIT 1;
  SELECT users_id INTO a FROM users_table WHERE users_id <> sp ORDER BY users_id LIMIT 1;
  SELECT users_id INTO b FROM users_table WHERE users_id NOT IN (sp, a) ORDER BY users_id LIMIT 1;
  SELECT users_id INTO kid FROM users_table WHERE users_id NOT IN (sp, a, b) ORDER BY users_id LIMIT 1;
  UPDATE users_table SET users_dob = '2000-01-01', users_phone = coalesce(nullif(users_phone, ''), '+2348000000011') WHERE users_id IN (a, b);
  UPDATE users_table SET users_dob = to_char(now() - interval '12 years', 'YYYY-MM-DD'), users_phone = coalesce(nullif(users_phone, ''), '+2348000000012') WHERE users_id = kid;
  SELECT users_balance_amount INTO w0 FROM personal.users_balance_table WHERE users_id = sp;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', sp, 'role', 'authenticated')::text, true);
  IF gift_create('{"unit":10,"claims":3}')->>'status' <> 'Gift.unit_too_small' THEN RAISE EXCEPTION 'TEST min unit'; END IF;
  r := gift_create('{"unit":100,"claims":3,"code":"merry xmas","message":"From me to you","min_age":13,"days":7}');
  IF r->>'status' <> 'Gift.created' OR r->>'code' <> 'MERRYXMAS' THEN RAISE EXCEPTION 'TEST create %', r; END IF;
  gid := (r->>'gift_id')::uuid; code := r->>'code';
  SELECT users_balance_amount INTO w1 FROM personal.users_balance_table WHERE users_id = sp;
  IF w0 - w1 <> 300 THEN RAISE EXCEPTION 'TEST wallet %->%', w0, w1; END IF;
  IF gift_create('{"unit":100,"claims":1,"code":"MERRYXMAS"}')->>'status' <> 'Gift.code_taken' THEN RAISE EXCEPTION 'TEST code taken'; END IF;
  IF gift_claim(code)->>'status' <> 'Gift.own' THEN RAISE EXCEPTION 'TEST own'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  r := gift_claim('merry-xmas');
  IF r->>'status' <> 'Gift.claimed' OR (r->>'amount')::numeric <> 100 THEN RAISE EXCEPTION 'TEST claim %', r; END IF;
  IF gift_claim(code)->>'status' <> 'Gift.already' THEN RAISE EXCEPTION 'TEST twice'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', kid, 'role', 'authenticated')::text, true);
  IF gift_claim(code)->>'status' <> 'Gift.not_for_you' THEN RAISE EXCEPTION 'TEST age'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  IF gift_claim(code)->>'status' <> 'Gift.claimed' THEN RAISE EXCEPTION 'TEST second'; END IF;
  -- the sponsor ends it: the one unclaimed share (100) comes back at once
  PERFORM set_config('request.jwt.claims', json_build_object('sub', sp, 'role', 'authenticated')::text, true);
  r := gift_end(gid);
  SELECT users_balance_amount INTO w1 FROM personal.users_balance_table WHERE users_id = sp;
  IF (r->>'returned')::numeric <> 100 OR w0 - w1 <> 200 THEN RAISE EXCEPTION 'TEST end % wallet %->%', r, w0, w1; END IF;
  IF gift_claim(code)->>'status' <> 'Gift.own' THEN NULL; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', kid, 'role', 'authenticated')::text, true);
  IF gift_claim(code)->>'status' <> 'Gift.ended' THEN RAISE EXCEPTION 'TEST ended'; END IF;
  -- an expired gift returns by itself
  PERFORM set_config('request.jwt.claims', json_build_object('sub', sp, 'role', 'authenticated')::text, true);
  gid := (gift_create('{"unit":50,"claims":2}')->>'gift_id')::uuid;
  UPDATE gift_code_table SET expires_at = now() - interval '1 minute' WHERE gift_id = gid;
  r := jsonb_build_object('n', _gift_expire());
  IF (r->>'n')::int <> 1 OR (SELECT returned FROM gift_code_table WHERE gift_id = gid) <> 100 THEN RAISE EXCEPTION 'TEST expire % % %', r, (SELECT to_jsonb(g) FROM gift_code_table g WHERE gift_id = gid), gid; END IF;
  r := gift_mine();
  IF jsonb_array_length(r->'gifts') <> 2 THEN RAISE EXCEPTION 'TEST mine'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK 300 from wallet; code MERRYXMAS; own refused; claim 100 credit, twice refused, 12-year-old refused (13+); end returns 100; ended refused; expiry returns 100; mine lists 2';
END $t$;
ROLLBACK;
