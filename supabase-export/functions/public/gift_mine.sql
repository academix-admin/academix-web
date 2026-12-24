-- schema:   public
-- function: gift_mine()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.gift_mine()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'personal'
AS $function$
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
END $function$;
