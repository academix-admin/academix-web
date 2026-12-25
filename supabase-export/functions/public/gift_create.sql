-- schema:   public
-- function: gift_create(p jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.gift_create(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'personal'
AS $function$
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
END $function$

