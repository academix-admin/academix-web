-- schema:   public
-- function: gift_claim(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.gift_claim(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
END $function$

