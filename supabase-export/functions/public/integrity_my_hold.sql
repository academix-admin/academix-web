-- schema:   public
-- function: integrity_my_hold(p_locale text, p_pool_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.integrity_my_hold(p_locale text, p_pool_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT COALESCE((
    SELECT jsonb_build_object('status', 'Hold.' || h.hold_status, 'amount', h.amount, 'release_at', h.created_at + INTERVAL '72 hours')
    FROM prize_hold_table h WHERE h.pools_id = p_pool_id AND h.users_id = auth.uid()
  ), jsonb_build_object('status', 'Hold.none'))
$function$

