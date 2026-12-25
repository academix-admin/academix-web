-- schema:   public
-- function: _practice_grade(p_question uuid, p_locale text, p_options jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._practice_grade(p_question uuid, p_locale text, p_options jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_type text; v_ids uuid[]; v_idents jsonb[]; n int; m int;
BEGIN
  SELECT array_agg(ot.options_id ORDER BY ot.options_id), array_agg(ot.options_identity ORDER BY ot.options_id), qtt.question_type_local_identity
  INTO v_ids, v_idents, v_type
  FROM options_table ot
  JOIN questions_table qt ON qt.questions_id = ot.questions_id
  JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
  WHERE ot.questions_id = p_question AND ot.options_is_correct
  GROUP BY qtt.question_type_local_identity;
  n := CASE WHEN jsonb_typeof(p_options) = 'array' THEN jsonb_array_length(p_options) ELSE 0 END;
  IF v_ids IS NULL OR n = 0 THEN
    RETURN false;
  END IF;
  CASE v_type
    WHEN 'QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.reverse' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1];
    WHEN 'QuestionType.slider' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1]
         AND ROUND((p_options->0->>'options_identity')::numeric, 3) = ROUND((SELECT translation FROM translate(v_idents[1], p_locale))::numeric, 3);
    WHEN 'QuestionType.fill_gap' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1]
         AND LOWER(TRIM(p_options->0->>'options_identity')) = LOWER(TRIM((SELECT translation FROM translate(v_idents[1], p_locale))));
    WHEN 'QuestionType.multiple_choice' THEN
      IF n <> cardinality(v_ids) THEN
        RETURN false;
      END IF;
      SELECT count(*) INTO m FROM unnest(v_ids) c
      WHERE c IN (SELECT (e->>'options_id')::uuid FROM jsonb_array_elements(p_options) e);
      RETURN m = cardinality(v_ids);
    ELSE
      RETURN false;
  END CASE;
EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range OR data_exception THEN
  RETURN false;
END;
$function$

