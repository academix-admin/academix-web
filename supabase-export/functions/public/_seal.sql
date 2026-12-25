-- schema:   public
-- function: _seal(p_uid uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._seal(p_uid uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN EXISTS (SELECT 1 FROM public.feed_setting_table WHERE official = p_uid) THEN 'business'
    ELSE (SELECT kind FROM public.verified_table WHERE users_id = p_uid AND ended_at IS NULL) END $function$

