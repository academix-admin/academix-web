-- schema:   public
-- function: _feed_public_card(p_quiz uuid, p_round integer, p_day integer, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_public_card(p_quiz uuid, p_round integer, p_day integer, p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH qs AS (SELECT q.*, row_number() OVER (ORDER BY q.share_question_position) - 1 AS at, count(*) OVER () AS n FROM share_question_table q WHERE q.share_quiz_id = p_quiz)
  SELECT _feed_quiz_json(p_quiz, '00000000-0000-0000-0000-000000000000', lower(left(coalesce(p_locale, 'en'), 2))) || jsonb_build_object('why', '[]'::jsonb, 'again', false,
    'question', jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note,
      'percent', CASE WHEN q.feed_answers >= 10 THEN round(100.0 * q.feed_rights / q.feed_answers)::int END,
      'correct', (SELECT o.share_option_id FROM share_option_table o WHERE o.share_question_id = q.share_question_id AND o.share_option_is_correct),
      'options', (SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body) ORDER BY md5(o.share_option_id::text)) FROM share_option_table o WHERE o.share_question_id = q.share_question_id)))
    FROM qs q WHERE q.at = (p_round + p_day) % q.n AND p_round < q.n $function$

