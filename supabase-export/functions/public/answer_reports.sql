-- schema:   public
-- function: answer_reports(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.answer_reports(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_02: open reports for administrators, one entry per question: the question, its answers with
-- the marked one, its explanation and source, every report, and how many settled paid games used it.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF NOT public._is_examiner(v_user) THEN
    RETURN jsonb_build_object('status', 'Report.not_allowed');
  END IF;
  RETURN jsonb_build_object('status', 'Report.list', 'questions', COALESCE((
    SELECT jsonb_agg(x.item ORDER BY x.n DESC, x.first_at)
    FROM (
      SELECT count(*) AS n, min(ar.created_at) AS first_at, jsonb_build_object(
        'questions_id', qt.questions_id,
        'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale)),
        'question_type_local_identity', qtt.question_type_local_identity,
        'topic', (SELECT translation FROM translate(tt.topics_identity, p_locale)),
        'suspended', qt.questions_suspended_at IS NOT NULL,
        'explanation', _question_explanation(qt.questions_id, p_locale),
        'source', NULLIF(btrim(COALESCE(qt.questions_source, '')), ''),
        'writer', get_user_fields((SELECT translation FROM translate(qt.questions_created_by, p_locale))::uuid, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
        'options', COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'options_id', ot.options_id,
            'options_identity', preserve_option_identity((SELECT translation FROM translate(ot.options_identity, p_locale)), qtt.question_type_local_identity),
            'correct', ot.options_is_correct) ORDER BY ot.options_created_at)
          FROM options_table ot WHERE ot.questions_id = qt.questions_id), '[]'::jsonb),
        'paid_games', (SELECT count(*) FROM _correction_pools(qt.questions_id)),
        'reports', jsonb_agg(jsonb_build_object(
            'reason', ar.reason, 'note', ar.note, 'at', ar.created_at, 'in_game', ar.pools_id IS NOT NULL,
            'by', get_user_fields(ar.users_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])) ORDER BY ar.created_at)
      ) AS item
      FROM answer_report_table ar
      JOIN questions_table qt ON qt.questions_id = ar.questions_id
      LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
      LEFT JOIN topics_table tt ON tt.topics_id = qt.topics_id
      WHERE ar.report_status = 'open'
      GROUP BY qt.questions_id, qtt.question_type_local_identity, tt.topics_identity
    ) x), '[]'::jsonb));
END;
$function$

