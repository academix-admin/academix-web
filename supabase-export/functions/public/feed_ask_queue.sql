-- schema:   public
-- function: feed_ask_queue(p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_ask_queue(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Feed.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', f.share_quiz_id, 'title', s.share_quiz_title, 'topic', f.feed_topic, 'scene', f.scene, 'username', u.users_username, 'seal', _seal(f.maker),
      'questions', (SELECT jsonb_agg(jsonb_build_object('body', q.share_question_body, 'note', q.share_question_note, 'options',
          (SELECT jsonb_agg(jsonb_build_object('text', o.share_option_body, 'correct', o.share_option_is_correct) ORDER BY o.share_option_position) FROM share_option_table o WHERE o.share_question_id = q.share_question_id)) ORDER BY q.share_question_position)
        FROM share_question_table q WHERE q.share_quiz_id = f.share_quiz_id)) ORDER BY f.ask_at)
    FROM (SELECT * FROM feed_quiz_table WHERE ask_at IS NOT NULL AND ask_no_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL AND maker <> auth.uid() ORDER BY ask_at LIMIT greatest(1, least(coalesce(p_limit, 10), 30))) f
    JOIN share_quiz_table s USING (share_quiz_id) JOIN users_table u ON u.users_id = f.maker), '[]'));
END $function$

