-- schema:   public
-- function: reel_save(p jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_save(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  RETURN _reel_put(p, auth.uid());
END $function$

