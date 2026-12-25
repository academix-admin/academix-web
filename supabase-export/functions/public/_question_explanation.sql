-- schema:   public
-- function: _question_explanation(p_question uuid, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._question_explanation(p_question uuid, p_locale text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _trust_01: the explanation in the player's language, else English, else none.
  SELECT NULLIF(btrim(COALESCE(qt.questions_explanation->>p_locale, qt.questions_explanation->>'en', '')), '')
  FROM questions_table qt WHERE qt.questions_id = p_question
$function$

