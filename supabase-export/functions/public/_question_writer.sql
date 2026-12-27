-- schema:   public
-- function: _question_writer(p_question uuid, p_created_by jsonb, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._question_writer(p_question uuid, p_created_by jsonb, p_locale text)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  WITH RECURSIVE way(code, n) AS (
    SELECT p_locale, 0
    UNION ALL
    SELECT t.from_code, w.n + 1 FROM way w JOIN public.content_translation_table t ON t.kind = 'question' AND t.content_id = p_question AND t.into_code = w.code AND t.state = 'approved' WHERE w.n < 10
  )
  SELECT u.users_id FROM (SELECT code, n FROM way ORDER BY n DESC LIMIT 1) f JOIN public.users_table u ON u.users_id::text = p_created_by ->> f.code
   WHERE f.n > 0 AND u.users_id::text IS DISTINCT FROM p_created_by ->> p_locale;
$function$

