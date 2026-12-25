-- schema:   public
-- function: _feed_answer(v_uid uuid, p_question uuid, p_option uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_answer(v_uid uuid, p_question uuid, p_option uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE f feed_quiz_table; v_right boolean;
BEGIN
  SELECT x.* INTO f FROM feed_quiz_table x JOIN share_question_table q USING (share_quiz_id) WHERE q.share_question_id = p_question AND x.hidden_at IS NULL;
  IF f.share_quiz_id IS NULL THEN RETURN 'gone'; END IF;
  SELECT share_option_is_correct INTO v_right FROM share_option_table WHERE share_option_id = p_option AND share_question_id = p_question;
  IF v_right IS NULL THEN RETURN 'bad'; END IF;
  INSERT INTO feed_seen_table (users_id, share_question_id, share_quiz_id) VALUES (v_uid, p_question, f.share_quiz_id) ON CONFLICT DO NOTHING;
  IF FOUND AND f.maker <> v_uid THEN INSERT INTO feed_event_table (share_quiz_id, kind) VALUES (f.share_quiz_id, 'show'); END IF;
  UPDATE feed_seen_table SET share_option_id = p_option, was_right = v_right, answered_at = now(), seen_at = now()
   WHERE users_id = v_uid AND share_question_id = p_question AND answered_at IS NULL;
  IF NOT FOUND THEN
    UPDATE feed_seen_table SET was_right = was_right OR v_right, seen_at = now() WHERE users_id = v_uid AND share_question_id = p_question;
    RETURN 'again';
  END IF;
  IF f.maker <> v_uid THEN
    INSERT INTO feed_event_table (share_quiz_id, share_question_id, kind) SELECT f.share_quiz_id, p_question, k FROM unnest(CASE WHEN v_right THEN ARRAY['answer', 'right'] ELSE ARRAY['answer'] END) k;
    PERFORM _feed_taste(v_uid, f.feed_topic, CASE WHEN v_right THEN 1.0 ELSE 0.5 END);
  END IF;
  RETURN CASE WHEN v_right THEN 'right' ELSE 'wrong' END;
END $function$

