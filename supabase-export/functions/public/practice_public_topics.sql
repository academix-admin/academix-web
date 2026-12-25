-- schema:   public
-- function: practice_public_topics(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_public_topics(p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object('status', 'Practice.topics', 'topics', COALESCE(jsonb_agg(x.j ORDER BY x.n DESC), '[]'::jsonb))
  FROM (
    SELECT _practice_topic_json(t.topics_id, p_locale) || jsonb_build_object('questions', count(*)) AS j, count(*) AS n
    FROM topics_table t
    CROSS JOIN LATERAL _practice_eligible(NULL, t.topics_id, p_locale) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE t.topics_visible
      AND qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    GROUP BY t.topics_id
    HAVING count(*) >= 3
    ORDER BY count(*) DESC
    LIMIT 30
  ) x
$function$

