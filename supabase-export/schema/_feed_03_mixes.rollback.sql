-- Back to before _feed_03. The quizzes stay, as ordinary ones with more questions.
BEGIN;
DROP FUNCTION public._feed_mix(int);
DROP FUNCTION public.feed_post_official(text, text, jsonb, text, text);
CREATE OR REPLACE FUNCTION public.feed_post_official(p_title text, p_topic text, p_questions jsonb, p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_owner uuid := (SELECT official FROM feed_setting_table); v jsonb;
BEGIN
  IF v_owner IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_official'); END IF;
  IF EXISTS (SELECT 1 FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) WHERE f.maker = v_owner AND f.locale = p_locale AND s.share_quiz_title = btrim(p_title)) THEN
    RETURN jsonb_build_object('status', 'Feed.already');
  END IF;
  v := _share_insert_quiz(v_owner, p_title, p_questions, 20, NULL, 5);
  PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_owner, p_topic, p_topic, p_topic, p_locale, NULL);
  UPDATE feed_quiz_table SET checked_at = now() WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;
  RETURN jsonb_build_object('status', 'Feed.ok', 'quiz', v ->> 'quiz_id', 'code', v ->> 'code');
END $function$;

REVOKE ALL ON FUNCTION public.feed_post_official(text, text, jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.feed_post_official(text, text, jsonb, text) TO service_role;
CREATE OR REPLACE FUNCTION public._feed_quiz_json(p_quiz uuid, p_uid uuid, p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('id', f.share_quiz_id, 'code', s.share_quiz_code, 'title', s.share_quiz_title, 'topic', f.feed_topic, 'subject', f.subject,
    'topic_name', coalesce(t.names ->> p_locale, t.names ->> 'en'), 'scene', f.scene, 'beat', f.beat, 'checked', f.checked_at IS NOT NULL, 'asked', CASE WHEN f.maker <> p_uid THEN NULL WHEN f.ask_no_at IS NOT NULL THEN 'no' WHEN f.ask_at IS NOT NULL THEN 'waiting' END,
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
  WHERE f.share_quiz_id = p_quiz $function$;

CREATE OR REPLACE FUNCTION public.feed_public(p_locale text DEFAULT 'en'::text, p_page integer DEFAULT 0, p_about text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- Checked quizzes, and people's own once 30 have seen them and nobody reported them. Subjects take turns. Each quiz comes round again
-- with its next question, and the day decides which question it starts on. [_search_02] p_about: one subject only, for what this phone likes.
DECLARE v_l text := lower(left(coalesce(p_locale, 'en'), 2)); v_nobody uuid := '00000000-0000-0000-0000-000000000000';
        v_page int := least(greatest(coalesce(p_page, 0), 0), 49); v_ids uuid[]; v_n int; v_day int := (extract(epoch FROM now()) / 86400)::int; v_cards jsonb;
BEGIN
  IF (SELECT count(*) FROM (SELECT 1 FROM feed_quiz_table WHERE locale = v_l AND hidden_at IS NULL LIMIT 20) x) < 20 OR p_about IS NOT NULL AND NOT EXISTS (SELECT 1 FROM feed_quiz_table WHERE locale = v_l AND hidden_at IS NULL AND subject = p_about) THEN v_l := 'en'; END IF;
  SELECT array_agg(share_quiz_id ORDER BY turn, score DESC, share_quiz_id) INTO v_ids FROM (
    SELECT x.*, row_number() OVER (PARTITION BY coalesce(subject, feed_topic) ORDER BY score DESC, share_quiz_id) AS turn FROM (
      SELECT f.share_quiz_id, f.feed_topic, f.subject, f.quality + 1.5 * exp(-extract(epoch FROM date_trunc('hour', now()) - f.published_at) / 604800.0) + (abs(hashtext(f.share_quiz_id::text || v_day)) % 100) / 60.0 AS score
        FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id)
       WHERE (p_about IS NULL OR f.subject = p_about) AND f.locale = v_l AND f.hidden_at IS NULL AND s.share_quiz_status = 'open'
         AND (f.checked_at IS NOT NULL OR (f.shows >= 30 AND NOT EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.share_quiz_id = f.share_quiz_id AND m.kind = 'report')))
       ORDER BY f.quality DESC LIMIT 400) x) y;
  v_n := coalesce(cardinality(v_ids), 0);
  IF v_n = 0 THEN RETURN '{"status": "Feed.ok", "cards": [], "more": false}'; END IF;
  SELECT coalesce(jsonb_agg(_feed_public_card(v_ids[(i % v_n) + 1], i / v_n, v_day, p_locale) ORDER BY i), '[]') INTO v_cards
    FROM generate_series(v_page * 20, v_page * 20 + 19) i WHERE i / v_n < 5;
  RETURN jsonb_build_object('status', 'Feed.ok', 'cards', (SELECT coalesce(jsonb_agg(c), '[]') FROM jsonb_array_elements(v_cards) c WHERE c <> 'null'), 'more', (v_page * 20 + 20) / v_n < 5);
END $function$;

CREATE OR REPLACE FUNCTION public.share_start(p_code text, p_name text DEFAULT NULL::text, p_first jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_guest boolean := public.is_guest();
  v_quiz public.share_quiz_table;
  v_attempt public.share_attempt_table;
  v_name text;
  v_past int;
  v_feed boolean;
  v_first uuid;
  v_first_option uuid;
  v_first_right boolean;
  v_first_ms int;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  IF v_quiz.share_quiz_owner = v_uid THEN
    RAISE EXCEPTION 'share_own_quiz';
  END IF;

  v_feed := EXISTS (SELECT 1 FROM public.feed_quiz_table WHERE share_quiz_id = v_quiz.share_quiz_id AND hidden_at IS NULL);

  SELECT * INTO v_attempt FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid
   FOR UPDATE;
  IF FOUND THEN
    IF v_attempt.share_attempt_done IS NOT NULL THEN
      RAISE EXCEPTION 'share_already_played';
    END IF;
    -- Resume where they were; the clock of the current question keeps running.
  ELSE
    IF v_quiz.share_quiz_status <> 'open' THEN
      RAISE EXCEPTION 'share_closed';
    END IF;
    IF v_guest THEN
      v_name := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
      IF char_length(v_name) NOT BETWEEN 2 AND 24 OR v_name !~ '^[[:alnum:] ._''-]+$' THEN
        RAISE EXCEPTION 'share_name_invalid';
      END IF;
    ELSE
      SELECT users_username INTO v_name FROM public.users_table WHERE users_id = v_uid;
      IF v_name IS NULL THEN
        RAISE EXCEPTION 'share_sign_up_required';
      END IF;
    END IF;

    IF v_feed AND p_first IS NOT NULL THEN
      SELECT q.share_question_id, o.share_option_id, o.share_option_is_correct INTO v_first, v_first_option, v_first_right
        FROM public.share_question_table q JOIN public.share_option_table o ON o.share_question_id = q.share_question_id
       WHERE q.share_quiz_id = v_quiz.share_quiz_id AND q.share_question_id::text = p_first ->> 'q' AND o.share_option_id::text = p_first ->> 'o'
         AND (SELECT count(*) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id) > 1;
      -- No time given counts as all of it.
      v_first_ms := least(v_quiz.share_quiz_seconds * 1000, CASE WHEN p_first ->> 'ms' ~ '^[0-9]{1,7}$' THEN (p_first ->> 'ms')::int ELSE v_quiz.share_quiz_seconds * 1000 END);
    END IF;

    INSERT INTO public.share_attempt_table
      (share_quiz_id, share_attempt_player, share_attempt_name, share_attempt_guest, share_attempt_order, share_attempt_served)
    VALUES (
      v_quiz.share_quiz_id, v_uid, v_name, v_guest,
      (SELECT array_agg(share_question_id ORDER BY (share_question_id = v_first) IS TRUE DESC, random()) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id),
      now() + interval '1 second')   -- _pace_01: the first card is up
    RETURNING * INTO v_attempt;
    UPDATE public.share_quiz_table SET share_quiz_plays = share_quiz_plays + 1 WHERE share_quiz_id = v_quiz.share_quiz_id;
    IF v_first IS NOT NULL THEN
      INSERT INTO public.share_answer_table (share_attempt_id, share_question_id, share_option_id, share_answer_right, share_answer_ms)
      VALUES (v_attempt.share_attempt_id, v_first, v_first_option, v_first_right, v_first_ms);
      UPDATE public.share_attempt_table SET share_attempt_index = 1, share_attempt_correct = v_first_right::int, share_attempt_ms = v_first_ms
       WHERE share_attempt_id = v_attempt.share_attempt_id RETURNING * INTO v_attempt;
    END IF;
    -- _hosts_01: playing a group's quiz makes you a member of the group.
    IF v_quiz.share_group_id IS NOT NULL THEN
      INSERT INTO public.share_group_member_table (share_group_id, users_id) VALUES (v_quiz.share_group_id, v_uid)
      ON CONFLICT DO NOTHING;
    END IF;
  END IF;

  v_past := floor(extract(epoch FROM now() - v_attempt.share_attempt_served) * 1000)::int;
  RETURN jsonb_build_object(
    'starts_in_ms', greatest(0, -v_past),
    'left_ms', greatest(0, v_quiz.share_quiz_seconds * 1000 - greatest(0, v_past)),
    'log', CASE WHEN v_feed THEN (SELECT coalesce(jsonb_agg(a.share_answer_right ORDER BY array_position(v_attempt.share_attempt_order, a.share_question_id)), '[]')
                                    FROM public.share_answer_table a WHERE a.share_attempt_id = v_attempt.share_attempt_id) END,
    'attempt_id', v_attempt.share_attempt_id,
    'index', v_attempt.share_attempt_index,
    'total', cardinality(v_attempt.share_attempt_order),
    'seconds', v_quiz.share_quiz_seconds,
    'served_at', v_attempt.share_attempt_served,
    'question', public._share_question_json(v_attempt));
END;
$function$;

DROP FUNCTION public._feed_seconds(text);
ALTER TABLE public.feed_quiz_table DROP COLUMN style;
NOTIFY pgrst, 'reload schema';
COMMIT;
