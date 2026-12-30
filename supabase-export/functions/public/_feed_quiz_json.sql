-- schema:   public
-- function: _feed_quiz_json(p_quiz uuid, p_uid uuid, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_quiz_json(p_quiz uuid, p_uid uuid, p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('id', f.share_quiz_id, 'code', s.share_quiz_code, 'title', s.share_quiz_title, 'topic', f.feed_topic, 'subject', f.subject,
    'topic_name', coalesce(t.names ->> p_locale, t.names ->> 'en'), 'scene', f.scene, 'beat', f.beat, 'style', f.style, 'checked', f.checked_at IS NOT NULL, 'asked', CASE WHEN f.maker <> p_uid THEN NULL WHEN f.ask_no_at IS NOT NULL THEN 'no' WHEN f.ask_at IS NOT NULL THEN 'waiting' END,
    'questions', (SELECT count(*) FROM share_question_table q WHERE q.share_quiz_id = f.share_quiz_id),
    'likes', f.likes, 'plays', f.plays, 'finish', CASE WHEN f.plays >= 10 THEN round(100.0 * f.finishes / f.plays)::int END,
    'comments', (SELECT count(*) FROM share_comment_table c WHERE c.share_quiz_id = f.share_quiz_id AND c.share_comment_hidden IS NULL),
    'maker', jsonb_build_object('id', f.maker, 'username', u.users_username, 'name', u.users_names, 'image', u.users_image,
      'seal', _seal(f.maker), 'official', f.maker = (SELECT official FROM feed_setting_table), 'me', f.maker = p_uid,
      'following', EXISTS (SELECT 1 FROM users_followers_table w WHERE w.users_id = p_uid AND w.users_creator_id = f.maker)),
    'liked', EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = p_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind = 'like'),
    'saved', EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = p_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind = 'save'),
    'played', EXISTS (SELECT 1 FROM share_attempt_table a WHERE a.share_attempt_player = p_uid AND a.share_quiz_id = f.share_quiz_id AND a.share_attempt_done IS NOT NULL))
  FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) JOIN users_table u ON u.users_id = f.maker JOIN feed_topic_table t ON t.feed_topic = f.feed_topic
  WHERE f.share_quiz_id = p_quiz $function$

