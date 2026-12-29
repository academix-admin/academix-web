-- schema:   public
-- function: _feed_put(p_quiz uuid, p_maker uuid, p_topic text, p_scene text, p_beat text, p_locale text, p_state text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_put(p_quiz uuid, p_maker uuid, p_topic text, p_scene text, p_beat text, p_locale text, p_state text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM feed_topic_table WHERE feed_topic = p_topic AND active) THEN RAISE EXCEPTION 'feed_topic_needed'; END IF;
  -- [_pictures_01] a picture and a beat are codes now; a phone that hasn't updated still sends the family alone.
  IF coalesce(p_scene, '') !~ '^[a-z]{2,20}(-[0-9a-z]{2})?$' THEN RAISE EXCEPTION 'feed_picture_needed'; END IF;
  IF coalesce(p_beat, '') !~ '^[a-z]{2,20}(-[0-9a-z]{2})?$' THEN RAISE EXCEPTION 'feed_beat_needed'; END IF;
  -- The feed shows the answers one by one, so a quiz with a prize can't be in it.
  IF EXISTS (SELECT 1 FROM share_reward_table WHERE share_quiz_id = p_quiz) THEN RAISE EXCEPTION 'feed_has_reward'; END IF;
  INSERT INTO feed_quiz_table (share_quiz_id, feed_topic, locale, scene, beat, maker, state_code)
  VALUES (p_quiz, p_topic, lower(left(coalesce(p_locale, 'en'), 2)), _feed_free_scene(p_maker, p_scene), p_beat, p_maker, p_state);
  INSERT INTO feed_search_table (share_quiz_id, search_text)
  SELECT p_quiz, left(_feed_plain(concat_ws(' ', s.share_quiz_title, t.names ->> 'en', t.names ->> 'fr', t.words, u.users_names, u.users_username,
           (SELECT string_agg(q.share_question_body || ' ' || o.share_option_body, ' ') FROM share_question_table q
              JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = p_quiz))), 4000)
    FROM share_quiz_table s JOIN users_table u ON u.users_id = p_maker JOIN feed_topic_table t ON t.feed_topic = p_topic WHERE s.share_quiz_id = p_quiz;
  -- [_search_02] what it is about, when its title says so: "Financial Accounting 3", "Accounting for beginners".
  UPDATE feed_quiz_table SET subject = _subject_of((SELECT share_quiz_title FROM share_quiz_table WHERE share_quiz_id = p_quiz), p_topic) WHERE share_quiz_id = p_quiz;
END $function$

