-- schema:   public
-- function: feed_open(p_quiz uuid, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_open(p_quiz uuid, p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account();
BEGIN
  IF NOT EXISTS (SELECT 1 FROM feed_quiz_table WHERE share_quiz_id = p_quiz AND hidden_at IS NULL) THEN RETURN '{"status": "Feed.gone"}'; END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'quiz', _feed_quiz_json(p_quiz, v_uid, lower(left(p_locale, 2))),
    'answers', (SELECT jsonb_agg(jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note, 'correct', o.share_option_id, 'words', o.share_option_body) ORDER BY q.share_question_position)
                  FROM share_question_table q JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = p_quiz));
END $function$

