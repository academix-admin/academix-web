-- schema:   public
-- function: practice_public_round(p_locale text, p_topic_id uuid, p_count integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_public_round(p_locale text, p_topic_id uuid, p_count integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_ids uuid[]; v_n int := LEAST(GREATEST(COALESCE(p_count, 10), 3), 10);
BEGIN
  SELECT array_agg(s.id) INTO v_ids FROM (
    SELECT e AS id
    FROM _practice_eligible(NULL, p_topic_id, _practice_locale(p_topic_id, p_locale)) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    ORDER BY random() LIMIT v_n) s;
  IF COALESCE(cardinality(v_ids), 0) < 3 THEN
    RETURN jsonb_build_object('status', 'Practice.not_enough', 'available', COALESCE(cardinality(v_ids), 0), 'topic', _practice_topic_json(p_topic_id, p_locale));
  END IF;
  RETURN jsonb_build_object(
    'status', 'Practice.ready',
    'total', cardinality(v_ids),
    'topic', _practice_topic_json(p_topic_id, p_locale),
    'questions', (
      SELECT jsonb_agg(
        _practice_question_json(q.id, p_locale, q.id::text)
        || jsonb_build_object('correct_options', COALESCE((SELECT jsonb_agg(ot.options_id) FROM options_table ot WHERE ot.questions_id = q.id AND ot.options_is_correct), '[]'::jsonb),
                              'explanation', _question_explanation(q.id, p_locale),
                              'source', (SELECT NULLIF(btrim(COALESCE(questions_source, '')), '') FROM questions_table WHERE questions_id = q.id))
        ORDER BY q.ord)
      FROM unnest(v_ids) WITH ORDINALITY AS q(id, ord)));
END;
$function$

