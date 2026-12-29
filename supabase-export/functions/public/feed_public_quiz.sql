-- schema:   public
-- function: feed_public_quiz(p_code text, p_locale text, p_question text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_public_quiz(p_code text, p_locale text DEFAULT 'en'::text, p_question text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- [_search_02] p_question: the start of the question that was shared, so the link opens on it.
DECLARE v_quiz uuid; v_at int;
BEGIN
  SELECT f.share_quiz_id INTO v_quiz FROM share_quiz_table s JOIN feed_quiz_table f USING (share_quiz_id)
   WHERE s.share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND s.share_quiz_status = 'open' AND f.hidden_at IS NULL;
  IF v_quiz IS NULL THEN RETURN '{"status": "Feed.gone"}'; END IF;
  IF p_question ~ '^[0-9a-f]{8}$' THEN
    SELECT x.at INTO v_at FROM (SELECT share_question_id AS id, (row_number() OVER (ORDER BY share_question_position) - 1)::int AS at FROM share_question_table WHERE share_quiz_id = v_quiz) x WHERE left(x.id::text, 8) = p_question LIMIT 1;
  END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'card', _feed_public_card(v_quiz, coalesce(v_at, 0), 0, p_locale),
    'answers', (SELECT jsonb_agg(jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note, 'correct', o.share_option_id, 'words', o.share_option_body) ORDER BY q.share_question_position)
                  FROM share_question_table q JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = v_quiz));
END $function$

