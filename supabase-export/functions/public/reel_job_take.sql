-- schema:   public
-- function: reel_job_take(p_key text, p_daily boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_job_take(p_key text, p_daily boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE j reel_post_table; r reel_table; s reel_setting_table; v_id uuid; v_quiet boolean; v_picture jsonb;
BEGIN
  IF NOT _reel_worker(p_key) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  SELECT * INTO s FROM reel_setting_table FOR UPDATE;   -- one at a time
  IF s.instagram_id IS NULL THEN RETURN '{"status": "Reel.nothing"}'; END IF;
  UPDATE reel_post_table SET state = 'failed', why = 'gave_up', done_at = now() WHERE state = 'sending' AND tries >= 5 AND sent_at < now() - interval '3 minutes';
  SELECT post_id INTO v_id FROM reel_post_table WHERE state = 'sending' AND sent_at < now() - interval '3 minutes' ORDER BY sent_at LIMIT 1;
  IF v_id IS NULL THEN SELECT post_id INTO v_id FROM reel_post_table WHERE state = 'now' ORDER BY asked_at LIMIT 1; END IF;
  v_quiet := v_id IS NULL AND p_daily AND NOT EXISTS (SELECT 1 FROM reel_post_table WHERE place = 'instagram' AND NOT by_hand AND state IN ('posted', 'sending') AND sent_at > now() - interval '20 hours');
  IF v_quiet AND s.daily THEN SELECT post_id INTO v_id FROM reel_post_table WHERE state = 'line' ORDER BY asked_at LIMIT 1; END IF;
  IF v_quiet AND v_id IS NULL AND s.questions THEN
    -- Short enough to read on a picture, from a quiz of ours that has been checked, and another topic than last time.
    INSERT INTO reel_post_table (question, place, state)
    SELECT q.share_question_id, 'instagram', 'now' FROM feed_quiz_table f JOIN share_quiz_table z USING (share_quiz_id) JOIN share_question_table q USING (share_quiz_id)
     WHERE f.maker = (SELECT official FROM feed_setting_table) AND f.checked_at IS NOT NULL AND f.hidden_at IS NULL AND f.locale = 'en' AND char_length(q.share_question_body) <= 90
       AND (SELECT count(*) BETWEEN 3 AND 4 AND max(char_length(o.share_option_body)) <= 34 FROM share_option_table o WHERE o.share_question_id = q.share_question_id)
       AND NOT EXISTS (SELECT 1 FROM reel_post_table p WHERE p.question = q.share_question_id)
     ORDER BY (f.feed_topic = (SELECT g.feed_topic FROM reel_post_table p JOIN share_question_table u ON u.share_question_id = p.question JOIN feed_quiz_table g ON g.share_quiz_id = u.share_quiz_id ORDER BY p.asked_at DESC LIMIT 1)) IS TRUE, random() LIMIT 1
    RETURNING post_id INTO v_id;
  END IF;
  IF v_id IS NULL THEN RETURN jsonb_build_object('status', 'Reel.nothing', 'renew', s.key_until < now() + interval '30 days', 'instagram_key', CASE WHEN s.key_until < now() + interval '30 days' THEN (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'instagram_key') END); END IF;
  UPDATE reel_post_table SET state = 'sending', tries = tries + 1, sent_at = now(), why = NULL WHERE post_id = v_id RETURNING * INTO j;
  SELECT * INTO r FROM reel_table WHERE reel = j.reel;
  IF j.question IS NOT NULL THEN
    SELECT jsonb_build_object('question', q.share_question_id, 'code', z.share_quiz_code, 'topic', f.feed_topic, 'body', q.share_question_body, 'options', (SELECT jsonb_agg(o.share_option_body ORDER BY o.share_option_position) FROM share_option_table o WHERE o.share_question_id = q.share_question_id))
      INTO v_picture FROM share_question_table q JOIN share_quiz_table z USING (share_quiz_id) JOIN feed_quiz_table f USING (share_quiz_id) WHERE q.share_question_id = j.question;
  END IF;
  RETURN jsonb_build_object('status', 'Reel.ok', 'post', j.post_id, 'picture', v_picture, 'container', j.container, 'video', r.video, 'cover', r.cover, 'caption', r.caption, 'instagram_id', s.instagram_id, 'renew', s.key_until < now() + interval '30 days',
    'instagram_key', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'instagram_key'));
END $function$

