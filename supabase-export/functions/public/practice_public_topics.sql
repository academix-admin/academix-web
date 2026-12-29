-- schema:   public
-- function: practice_public_topics(p_locale text, p_search_key text, p_skip integer, p_limit_by integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_public_topics(p_locale text, p_search_key text DEFAULT NULL::text, p_skip integer DEFAULT 0, p_limit_by integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- [_search_01] pages of at most 50, most questions first; one more is read to know whether there are more.
  -- [_search_02] a name also matches when nearly spelled or said in everyday words (_find_subjects), the closest first.
  WITH meant AS (SELECT s.topics_id, s.score FROM _find_subjects(p_search_key) s
  ), named AS (
    SELECT t.topics_id, coalesce(m.score, 0) AS score FROM topics_table t LEFT JOIN meant m USING (topics_id)
    WHERE t.topics_visible
      AND (NULLIF(btrim(p_search_key), '') IS NULL
        OR m.topics_id IS NOT NULL OR strpos(lower((SELECT translation FROM translate(t.topics_identity, p_locale))), lower(btrim(p_search_key))) > 0)
  ), counted AS (
    SELECT n.topics_id, n.score, count(*) AS n
    FROM named n
    CROSS JOIN LATERAL _practice_eligible(NULL, n.topics_id, _practice_locale(n.topics_id, p_locale)) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    GROUP BY n.topics_id, n.score
    HAVING count(*) >= 3
  ), page AS (
    SELECT c.topics_id, c.n, row_number() OVER (ORDER BY c.score DESC, c.n DESC, c.topics_id) AS at
    FROM counted c
    ORDER BY c.score DESC, c.n DESC, c.topics_id
    OFFSET greatest(coalesce(p_skip, 0), 0)
    LIMIT least(greatest(coalesce(p_limit_by, 30), 1), 50) + 1
  ), numbered AS (
    SELECT p.*, row_number() OVER (ORDER BY p.at) AS k FROM page p
  )
  SELECT jsonb_build_object('status', 'Practice.topics',
    'topics', COALESCE(jsonb_agg(_practice_topic_json(x.topics_id, p_locale) || jsonb_build_object('questions', x.n) ORDER BY x.at)
                FILTER (WHERE x.k <= least(greatest(coalesce(p_limit_by, 30), 1), 50)), '[]'::jsonb),
    'more', count(*) > least(greatest(coalesce(p_limit_by, 30), 1), 50))
  FROM numbered x
$function$

