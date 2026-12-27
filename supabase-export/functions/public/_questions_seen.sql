-- schema:   public
-- function: _questions_seen(p_users uuid[], p_topic uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._questions_seen(p_users uuid[], p_topic uuid)
 RETURNS uuid[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT coalesce(array_agg(DISTINCT t.content_id), '{}') FROM public.content_translation_table t
   WHERE t.kind = 'question' AND (p_topic IS NULL OR t.topics_id = p_topic) AND (t.users_id = ANY (p_users) OR t.shown_to && p_users);
$function$

