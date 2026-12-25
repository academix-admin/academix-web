-- schema:   public
-- function: play_credit_summary(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
$function$

