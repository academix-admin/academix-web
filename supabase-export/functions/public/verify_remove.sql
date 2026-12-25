-- schema:   public
-- function: verify_remove(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.verify_remove(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Verify.not_allowed"}'; END IF;
  RETURN CASE WHEN _seal_end(p_user, 'examiner') THEN '{"status": "Verify.ok"}' ELSE '{"status": "Verify.gone"}' END::jsonb;
END $function$

