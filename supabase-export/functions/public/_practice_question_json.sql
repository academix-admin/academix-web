-- schema:   public
-- function: _practice_question_json(p_question uuid, p_locale text, p_seed text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._practice_question_json(p_question uuid, p_locale text, p_seed text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object(
    'question_data', jsonb_build_object(
      'questions_id', qt.questions_id,
      'questions_image', qt.questions_image,
      'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale))
    ),
    'options_data', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'options_id', ot.options_id,
        'options_image', ot.options_image,
        'options_identity', preserve_option_identity((SELECT translation FROM translate(ot.options_identity, p_locale)), qtt.question_type_local_identity),
        'options_min', ot.options_min,
        'options_max', ot.options_max,
        'options_unit', ot.options_unit,
        'options_selected', false
      ) ORDER BY md5(p_seed || ot.options_id::text))
      FROM options_table ot WHERE ot.questions_id = qt.questions_id), '[]'::jsonb),
    'question_time_data', jsonb_build_object('question_time_id', qtit.question_time_id, 'question_time_value', qtit.question_time_value),
    'question_type_data', jsonb_build_object(
      'question_type_id', qtt.question_type_id,
      'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity, p_locale)),
      'question_type_local_identity', qtt.question_type_local_identity
    )
  )
  FROM questions_table qt
  LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
  LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
  WHERE qt.questions_id = p_question
$function$

