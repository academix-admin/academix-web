-- schema:   public
-- function: _translator_proven(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._translator_proven(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- Enough approved, and most of the latest twenty.
  SELECT count(*) FILTER (WHERE state = 'approved') >= public._translate_cfg('translate_prove', 5) AND
         (SELECT count(*) FILTER (WHERE l.state = 'approved') * 10 >= count(*) * 7 FROM (SELECT state FROM public.content_translation_table WHERE users_id = p_user AND state IN ('approved', 'refused') ORDER BY checked_at DESC LIMIT 20) l)
    FROM public.content_translation_table WHERE users_id = p_user;
$function$

