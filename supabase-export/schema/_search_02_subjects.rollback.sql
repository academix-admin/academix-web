-- Back to before _search_02. Quizzes _feed_fill posted stay: they are ordinary official quizzes.
BEGIN;
DROP TRIGGER practice_taste ON public.practice_round_table;
DROP FUNCTION public.feed_public(text, int, text);
CREATE OR REPLACE FUNCTION public._feed_quiz_json(p_quiz uuid, p_uid uuid, p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('id', f.share_quiz_id, 'code', s.share_quiz_code, 'title', s.share_quiz_title, 'topic', f.feed_topic,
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
END $function$;

CREATE OR REPLACE FUNCTION public._feed_take_events(p_uid uuid, p_events jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE e jsonb; v_id uuid; f feed_quiz_table; v_new boolean; v_uuid text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
BEGIN
  IF jsonb_typeof(p_events) IS DISTINCT FROM 'array' THEN RETURN; END IF;
  FOR e IN SELECT v FROM jsonb_array_elements(p_events) WITH ORDINALITY a(v, o) WHERE o <= 100 AND jsonb_typeof(v) = 'object' AND v ->> 'q' ~ v_uuid ORDER BY o LOOP
    v_id := (e ->> 'q')::uuid;
    IF e ->> 'k' = 'answer' THEN
      IF e ->> 'o' ~ v_uuid THEN PERFORM _feed_answer(p_uid, v_id, (e ->> 'o')::uuid); END IF;
      CONTINUE;
    END IF;
    SELECT x.* INTO f FROM feed_quiz_table x JOIN share_question_table q USING (share_quiz_id) WHERE q.share_question_id = v_id;
    CONTINUE WHEN f.share_quiz_id IS NULL OR e ->> 'k' NOT IN ('show', 'skip');
    INSERT INTO feed_seen_table (users_id, share_question_id, share_quiz_id) VALUES (p_uid, v_id, f.share_quiz_id) ON CONFLICT DO NOTHING;
    v_new := FOUND;
    CONTINUE WHEN NOT v_new OR f.maker = p_uid;
    INSERT INTO feed_event_table (share_quiz_id, kind) VALUES (f.share_quiz_id, 'show');
    IF e ->> 'k' = 'skip' THEN
      INSERT INTO feed_event_table (share_quiz_id, kind) VALUES (f.share_quiz_id, 'skip');
      PERFORM _feed_taste(p_uid, f.feed_topic, -0.6);
    END IF;
  END LOOP;
END $function$;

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
END $function$;

CREATE OR REPLACE FUNCTION public.feed_mark(p_quiz uuid, p_kind text, p_on boolean DEFAULT true, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account(); f feed_quiz_table; v_by numeric; v_reports int;
BEGIN
  SELECT * INTO f FROM feed_quiz_table WHERE share_quiz_id = p_quiz;
  IF f.share_quiz_id IS NULL OR p_kind NOT IN ('like', 'save', 'share', 'play', 'hide', 'report') THEN RETURN jsonb_build_object('status', 'Feed.gone'); END IF;
  v_by := CASE p_kind WHEN 'like' THEN 1.5 WHEN 'save' THEN 1 WHEN 'share' THEN 2 WHEN 'play' THEN 2 WHEN 'hide' THEN -3 ELSE 0 END;
  IF p_on THEN
    INSERT INTO feed_mark_table (users_id, share_quiz_id, kind, state_code, note) VALUES (v_uid, p_quiz, p_kind, _feed_state(), left(p_note, 200)) ON CONFLICT DO NOTHING;
  ELSIF p_kind IN ('like', 'save', 'hide') THEN
    DELETE FROM feed_mark_table WHERE users_id = v_uid AND share_quiz_id = p_quiz AND kind = p_kind;
    v_by := -v_by;
  ELSE RETURN jsonb_build_object('status', 'Feed.ok');
  END IF;
  IF FOUND AND f.maker <> v_uid THEN
    IF p_kind IN ('like', 'save', 'share') THEN INSERT INTO feed_event_table (share_quiz_id, kind, n) VALUES (p_quiz, p_kind, CASE WHEN p_on THEN 1 ELSE -1 END); END IF;
    PERFORM _feed_taste(v_uid, f.feed_topic, v_by);
  END IF;
  -- Five different people: out of the feed until a person looks (never for one Academix has checked).
  IF p_kind = 'report' AND f.checked_at IS NULL AND f.hidden_at IS NULL THEN
    SELECT count(*) INTO v_reports FROM feed_mark_table WHERE share_quiz_id = p_quiz AND kind = 'report';
    IF v_reports >= 5 THEN UPDATE feed_quiz_table SET hidden_at = now(), hidden_why = 'reports' WHERE share_quiz_id = p_quiz; END IF;
  END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'on', p_on);
END $function$;

CREATE OR REPLACE FUNCTION public.feed_next(p_locale text DEFAULT 'en'::text, p_mode text DEFAULT 'you'::text, p_have uuid[] DEFAULT '{}'::uuid[], p_events jsonb DEFAULT '[]'::jsonb, p_first uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 6)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := _share_account(); v_state text := _feed_state(); v_limit int := greatest(1, least(coalesce(p_limit, 6), 12));
  v_locale text := lower(left(coalesce(p_locale, 'en'), 2)); v_have uuid[] := coalesce(p_have[1:200], '{}');
  v_level numeric; v_cands jsonb; v_out jsonb := '[]'; c jsonb; v_at int; v_i int; v_topic text; v_maker text; v_quizzes text[] := '{}'; v_need int;
BEGIN
  PERFORM _feed_take_events(v_uid, p_events);
  SELECT CASE WHEN count(*) >= 5 THEN 100.0 * count(*) FILTER (WHERE was_right) / count(*) ELSE 65 END INTO v_level
    FROM (SELECT was_right FROM feed_seen_table WHERE users_id = v_uid AND answered_at IS NOT NULL ORDER BY seen_at DESC LIMIT 60) x;
  -- What came last on the phone, so the next is a different topic and maker.
  SELECT f.feed_topic, f.maker::text INTO v_topic, v_maker FROM share_question_table q JOIN feed_quiz_table f USING (share_quiz_id)
   WHERE q.share_question_id = v_have[cardinality(v_have)];

  WITH follow AS (SELECT users_creator_id AS id FROM users_followers_table WHERE users_id = v_uid),
  taste AS (SELECT feed_topic, weight FROM feed_taste_table WHERE users_id = v_uid),
  recent AS MATERIALIZED (SELECT share_quiz_id, count(*) AS n FROM feed_seen_table WHERE users_id = v_uid AND seen_at > now() - interval '1 day' GROUP BY 1),
  ids AS (   -- a few hundred worth scoring, each found by an index
    (SELECT share_quiz_id FROM feed_quiz_table WHERE p_mode <> 'following' AND locale = v_locale AND hidden_at IS NULL ORDER BY quality DESC LIMIT 200)
    UNION (SELECT share_quiz_id FROM feed_quiz_table WHERE p_mode <> 'following' AND locale = v_locale AND hidden_at IS NULL ORDER BY published_at DESC LIMIT 60)
    UNION (SELECT x.share_quiz_id FROM taste t CROSS JOIN LATERAL (SELECT share_quiz_id FROM feed_quiz_table f WHERE f.locale = v_locale AND f.feed_topic = t.feed_topic
             AND f.hidden_at IS NULL ORDER BY f.quality DESC LIMIT 40) x WHERE p_mode <> 'following' AND t.weight > 0)
    UNION (SELECT x.share_quiz_id FROM follow w CROSS JOIN LATERAL (SELECT share_quiz_id FROM feed_quiz_table f WHERE f.maker = w.id AND f.hidden_at IS NULL
             ORDER BY f.published_at DESC LIMIT 20) x LIMIT 300)
    UNION (SELECT p_first WHERE p_first IS NOT NULL)),
  open AS (
    SELECT f.*, n.share_question_id AS qid, n.feed_answers AS qa, n.feed_rights AS qr, n.again, coalesce(t.weight, 0) AS w, (f.maker IN (SELECT id FROM follow)) AS followed,
           coalesce(d.n, 0) AS tired
      FROM ids JOIN feed_quiz_table f USING (share_quiz_id) JOIN share_quiz_table sq USING (share_quiz_id) LEFT JOIN taste t ON t.feed_topic = f.feed_topic LEFT JOIN recent d USING (share_quiz_id)
      CROSS JOIN LATERAL (   -- its next question for this person; one they got wrong or passed over may come back after 3 days
        SELECT q.share_question_id, q.feed_answers, q.feed_rights, s.users_id IS NOT NULL AS again
          FROM share_question_table q LEFT JOIN feed_seen_table s ON s.users_id = v_uid AND s.share_question_id = q.share_question_id
         WHERE q.share_quiz_id = f.share_quiz_id AND NOT q.share_question_id = ANY (v_have)
           AND (s.users_id IS NULL OR (s.was_right IS NOT TRUE AND s.seen_at < now() - interval '3 days') OR f.share_quiz_id = p_first)
         ORDER BY s.users_id IS NOT NULL, q.share_question_position LIMIT 1) n
     WHERE f.hidden_at IS NULL AND sq.share_quiz_status = 'open' AND (f.maker <> v_uid OR f.share_quiz_id = p_first)
       AND NOT EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = v_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind IN ('hide', 'report'))),
  scored AS (
    SELECT o.*, CASE WHEN o.share_quiz_id = p_first THEN 1000 ELSE 0 END
      + CASE WHEN w > 0 THEN w * 1.1 ELSE w * 1.6 END + CASE WHEN followed THEN 4 ELSE 0 END + CASE WHEN state_code = v_state THEN 1.4 ELSE 0 END + quality
      + 1.6 - abs(CASE WHEN qa >= 10 THEN 100.0 * qr / qa ELSE 65 END - v_level) / 18.0
      + 1.5 * exp(-extract(epoch FROM now() - published_at) / 604800.0) + CASE WHEN shows < 50 THEN 1.2 ELSE 0 END
      + random() * 1.8 - tired * 2.5 - CASE WHEN again THEN 3 ELSE 0 END AS score
    FROM open o ORDER BY score DESC LIMIT 80)
  SELECT coalesce(jsonb_agg(jsonb_build_object('quiz', share_quiz_id, 'q', qid, 'topic', feed_topic, 'maker', maker, 'again', again, 'first', share_quiz_id = p_first,
           'why', to_jsonb(array_remove(ARRAY[CASE WHEN w >= 1 THEN 'topic' END, CASE WHEN followed THEN 'follow' END, CASE WHEN state_code = v_state THEN 'state' END,
             CASE WHEN plays >= 10 AND finishes * 100 / plays >= 70 THEN 'finish' END, CASE WHEN published_at > now() - interval '3 days' THEN 'new' END], NULL))) ORDER BY score DESC), '[]')
    INTO v_cands FROM scored;

  -- Best first, but never the same maker or topic twice running while there is another.
  WHILE jsonb_array_length(v_out) < v_limit AND jsonb_array_length(v_cands) > 0 LOOP
    v_at := NULL;
    FOR v_need IN REVERSE 2..0 LOOP
      FOR v_i IN 0..jsonb_array_length(v_cands) - 1 LOOP
        c := v_cands -> v_i;
        IF (c ->> 'first')::boolean OR (CASE WHEN c ->> 'topic' IS DISTINCT FROM v_topic THEN 1 ELSE 0 END + CASE WHEN c ->> 'maker' IS DISTINCT FROM v_maker THEN 1 ELSE 0 END) >= v_need THEN v_at := v_i; EXIT; END IF;
      END LOOP;
      EXIT WHEN v_at IS NOT NULL;
    END LOOP;
    c := v_cands -> v_at; v_cands := v_cands - v_at; v_topic := c ->> 'topic'; v_maker := c ->> 'maker';
    v_out := v_out || jsonb_build_array(_feed_quiz_json((c ->> 'quiz')::uuid, v_uid, v_locale) || jsonb_build_object('why', c -> 'why', 'again', c -> 'again',
      'question', (SELECT jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note,
          'percent', CASE WHEN q.feed_answers >= 10 THEN round(100.0 * q.feed_rights / q.feed_answers)::int END,
          'correct', (SELECT o.share_option_id FROM share_option_table o WHERE o.share_question_id = q.share_question_id AND o.share_option_is_correct), 'options',
          (SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body) ORDER BY md5(v_uid::text || o.share_option_id::text))
             FROM share_option_table o WHERE o.share_question_id = q.share_question_id)) FROM share_question_table q WHERE q.share_question_id = (c ->> 'q')::uuid)));
  END LOOP;
  RETURN jsonb_build_object('status', 'Feed.ok', 'cards', v_out, 'following', EXISTS (SELECT 1 FROM users_followers_table WHERE users_id = v_uid));
END $function$;

CREATE OR REPLACE FUNCTION public.feed_public(p_locale text DEFAULT 'en'::text, p_page integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
-- Checked quizzes, and people's own once 30 have seen them and nobody reported them. Subjects take turns. Each quiz comes round again
-- with its next question, and the day decides which question it starts on.
DECLARE v_l text := lower(left(coalesce(p_locale, 'en'), 2)); v_nobody uuid := '00000000-0000-0000-0000-000000000000';
        v_page int := least(greatest(coalesce(p_page, 0), 0), 49); v_ids uuid[]; v_n int; v_day int := (extract(epoch FROM now()) / 86400)::int; v_cards jsonb;
BEGIN
  IF (SELECT count(*) FROM (SELECT 1 FROM feed_quiz_table WHERE locale = v_l AND hidden_at IS NULL LIMIT 20) x) < 20 THEN v_l := 'en'; END IF;
  SELECT array_agg(share_quiz_id ORDER BY turn, score DESC, share_quiz_id) INTO v_ids FROM (
    SELECT x.*, row_number() OVER (PARTITION BY feed_topic ORDER BY score DESC, share_quiz_id) AS turn FROM (
      SELECT f.share_quiz_id, f.feed_topic, f.quality + 1.5 * exp(-extract(epoch FROM date_trunc('hour', now()) - f.published_at) / 604800.0) + (abs(hashtext(f.share_quiz_id::text || v_day)) % 100) / 60.0 AS score
        FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id)
       WHERE f.locale = v_l AND f.hidden_at IS NULL AND s.share_quiz_status = 'open'
         AND (f.checked_at IS NOT NULL OR (f.shows >= 30 AND NOT EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.share_quiz_id = f.share_quiz_id AND m.kind = 'report')))
       ORDER BY f.quality DESC LIMIT 400) x) y;
  v_n := coalesce(cardinality(v_ids), 0);
  IF v_n = 0 THEN RETURN '{"status": "Feed.ok", "cards": [], "more": false}'; END IF;
  SELECT coalesce(jsonb_agg(_feed_public_card(v_ids[(i % v_n) + 1], i / v_n, v_day, p_locale) ORDER BY i), '[]') INTO v_cards
    FROM generate_series(v_page * 20, v_page * 20 + 19) i WHERE i / v_n < 5;
  RETURN jsonb_build_object('status', 'Feed.ok', 'cards', (SELECT coalesce(jsonb_agg(c), '[]') FROM jsonb_array_elements(v_cards) c WHERE c <> 'null'), 'more', (v_page * 20 + 20) / v_n < 5);
END $function$;

CREATE OR REPLACE FUNCTION public.feed_search(p_locale text DEFAULT 'en'::text, p_text text DEFAULT ''::text, p_limit integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE v_uid uuid := _share_account(); v_state text := _feed_state(); v_locale text := lower(left(coalesce(p_locale, 'en'), 2));
  v_limit int := greatest(1, least(coalesce(p_limit, 12), 30)); v_words text[]; v_any boolean; v_quizzes jsonb; v_people jsonb;
BEGIN
  v_words := ARRAY(SELECT DISTINCT w FROM unnest(string_to_array(_feed_plain(left(p_text, 80)), ' ')) w
                    WHERE length(w) > 1 AND w NOT IN ('the', 'of', 'in', 'is', 'for', 'and', 'about', 'quiz', 'le', 'la', 'les', 'de', 'des', 'du', 'et', 'sur') LIMIT 6);
  IF cardinality(v_words) = 0 THEN
    WITH hot AS (SELECT m.share_quiz_id, sum(CASE WHEN m.state_code = v_state THEN 3 ELSE 1 END) AS n, bool_or(m.state_code = v_state) AS here
                   FROM feed_mark_table m WHERE m.kind IN ('like', 'share', 'play') AND m.created_at > now() - interval '3 days' GROUP BY 1 ORDER BY 2 DESC LIMIT 100)
    SELECT coalesce(jsonb_agg(_feed_quiz_json(x.share_quiz_id, v_uid, v_locale) ORDER BY x.o DESC), '[]'), coalesce(bool_or(x.here), false) INTO v_quizzes, v_any
      FROM (SELECT f.share_quiz_id, coalesce(h.n, 0) * 100 + f.quality AS o, h.here FROM feed_quiz_table f LEFT JOIN hot h USING (share_quiz_id)
             WHERE f.hidden_at IS NULL AND f.locale = v_locale ORDER BY 2 DESC LIMIT v_limit) x;
    RETURN jsonb_build_object('status', 'Feed.ok', 'rising', true, 'state', CASE WHEN v_any THEN v_state END, 'quizzes', v_quizzes, 'people', '[]'::jsonb);
  END IF;
  PERFORM set_config('pg_trgm.word_similarity_threshold', '0.5', true);
  -- Every word must be somewhere in it, nearly spelled is enough; a hit in the title counts most, then the topic.
  SELECT coalesce(jsonb_agg(_feed_quiz_json(x.share_quiz_id, v_uid, v_locale) ORDER BY x.o DESC), '[]') INTO v_quizzes
    FROM (SELECT f.share_quiz_id, f.quality * 0.15 + CASE WHEN f.locale = v_locale THEN 0.5 ELSE 0 END + (SELECT sum(
                 3 * word_similarity(w, _feed_plain(s.share_quiz_title)) + 1.5 * word_similarity(w, _feed_plain((t.names ->> 'en') || ' ' || (t.names ->> 'fr'))) + word_similarity(w, f.search_text)) FROM unnest(v_words) w) AS o
            FROM (SELECT q.*, d.search_text FROM feed_search_table d JOIN feed_quiz_table q USING (share_quiz_id)   -- the best few hundred matches are scored closely
                   WHERE q.hidden_at IS NULL AND v_words[1] <% d.search_text AND NOT EXISTS (SELECT 1 FROM unnest(v_words) w WHERE NOT (w <% d.search_text))
                   ORDER BY q.quality DESC LIMIT 200) f JOIN share_quiz_table s USING (share_quiz_id) JOIN feed_topic_table t ON t.feed_topic = f.feed_topic
           WHERE s.share_quiz_status = 'open' ORDER BY o DESC LIMIT v_limit) x;
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', x.users_id, 'username', x.users_username, 'name', x.users_names, 'image', x.users_image, 'quizzes', x.n, 'seal', _seal(x.users_id),
           'following', EXISTS (SELECT 1 FROM users_followers_table w WHERE w.users_id = v_uid AND w.users_creator_id = x.users_id)) ORDER BY x.o DESC, x.n DESC), '[]') INTO v_people
    FROM (SELECT u.users_id, u.users_username, u.users_names, u.users_image, m.n, (SELECT min(word_similarity(w, _feed_plain(u.users_names || ' ' || u.users_username))) FROM unnest(v_words) w) AS o
            FROM (SELECT maker, count(*) n FROM feed_quiz_table WHERE hidden_at IS NULL GROUP BY 1) m JOIN users_table u ON u.users_id = m.maker WHERE u.users_id <> v_uid ORDER BY o DESC LIMIT 5) x
   WHERE x.o >= 0.6;
  RETURN jsonb_build_object('status', 'Feed.ok', 'rising', false, 'quizzes', v_quizzes, 'people', v_people);
END $function$;

CREATE OR REPLACE FUNCTION public.practice_public_topics(p_locale text, p_search_key text DEFAULT NULL::text, p_skip integer DEFAULT 0, p_limit_by integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- [_search_01] pages of at most 50, most questions first; one more is read to know whether there are more.
  WITH named AS (
    SELECT t.topics_id FROM topics_table t
    WHERE t.topics_visible
      AND (NULLIF(btrim(p_search_key), '') IS NULL
        OR strpos(lower((SELECT translation FROM translate(t.topics_identity, p_locale))), lower(btrim(p_search_key))) > 0)
  ), counted AS (
    SELECT n.topics_id, count(*) AS n
    FROM named n
    CROSS JOIN LATERAL _practice_eligible(NULL, n.topics_id, p_locale) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    GROUP BY n.topics_id
    HAVING count(*) >= 3
  ), page AS (
    SELECT c.topics_id, c.n, row_number() OVER (ORDER BY c.n DESC, c.topics_id) AS at
    FROM counted c
    ORDER BY c.n DESC, c.topics_id
    OFFSET greatest(coalesce(p_skip, 0), 0)
    LIMIT least(greatest(coalesce(p_limit_by, 30), 1), 50) + 1
  ), numbered AS (
    SELECT p.*, row_number() OVER (ORDER BY p.at) AS k FROM page p
  )
  SELECT jsonb_build_object('status', 'Practice.topics',
    'topics', COALESCE(jsonb_agg(_practice_topic_json(x.topics_id, p_locale) || jsonb_build_object('questions', x.n) ORDER BY x.at)
                FILTER (WHERE x.k <= least(greatest(coalesce(p_limit_by, 30), 1), 50)), '[]'::jsonb),
    'more', count(*) > least(greatest(coalesce(p_limit_by, 30), 1), 50))
  FROM numbered x
$function$;
CREATE OR REPLACE FUNCTION public.practice_public_round(p_locale text, p_topic_id uuid, p_count integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_ids uuid[]; v_n int := LEAST(GREATEST(COALESCE(p_count, 10), 3), 10);
BEGIN
  SELECT array_agg(s.id) INTO v_ids FROM (
    SELECT e AS id
    FROM _practice_eligible(NULL, p_topic_id, p_locale) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    ORDER BY random() LIMIT v_n) s;
  IF COALESCE(cardinality(v_ids), 0) < 3 THEN
    RETURN jsonb_build_object('status', 'Practice.not_enough', 'available', COALESCE(cardinality(v_ids), 0), 'topic', _practice_topic_json(p_topic_id, p_locale));
  END IF;
  RETURN jsonb_build_object(
    'status', 'Practice.ready',
    'total', cardinality(v_ids),
    'topic', _practice_topic_json(p_topic_id, p_locale),
    'questions', (
      SELECT jsonb_agg(
        _practice_question_json(q.id, p_locale, q.id::text)
        || jsonb_build_object('correct_options', COALESCE((SELECT jsonb_agg(ot.options_id) FROM options_table ot WHERE ot.questions_id = q.id AND ot.options_is_correct), '[]'::jsonb),
                              'explanation', _question_explanation(q.id, p_locale),
                              'source', (SELECT NULLIF(btrim(COALESCE(questions_source, '')), '') FROM questions_table WHERE questions_id = q.id))
        ORDER BY q.ord)
      FROM unnest(v_ids) WITH ORDINALITY AS q(id, ord)));
END;
$function$;
CREATE OR REPLACE FUNCTION public.practice_start(p_locale text, p_topic_id uuid, p_count integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_ids uuid[]; v_n int; v_avail int; v_id uuid; v_today int;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT count(*) INTO v_today FROM practice_round_table WHERE users_id = v_user AND started_at > now() - INTERVAL '1 day';
  IF v_today >= 60 THEN
    RETURN jsonb_build_object('status', 'Practice.limit');
  END IF;
  v_n := LEAST(GREATEST(COALESCE(p_count, 10), 3), 10);
  SELECT count(*) INTO v_avail FROM _practice_eligible(v_user, p_topic_id, p_locale);
  IF v_avail < 3 THEN
    RETURN jsonb_build_object('status', 'Practice.not_enough', 'available', v_avail, 'topic', _practice_topic_json(p_topic_id, p_locale));
  END IF;
  SELECT array_agg(e) INTO v_ids FROM (SELECT e FROM _practice_eligible(v_user, p_topic_id, p_locale) e ORDER BY random() LIMIT v_n) s;
  INSERT INTO practice_round_table (users_id, topics_id, questions, locale)
  VALUES (v_user, p_topic_id, v_ids, COALESCE(p_locale, 'en'))
  RETURNING practice_round_id INTO v_id;
  RETURN jsonb_build_object('status', 'Practice.ready', 'practice_round_id', v_id, 'total', cardinality(v_ids),
                            'topic', _practice_topic_json(p_topic_id, p_locale));
END;
$function$;
CREATE OR REPLACE FUNCTION public.practice_available(p_locale text, p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_avail int;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  -- The same rule as practice_start: a round needs 3 questions you may practise on the topic.
  SELECT count(*) INTO v_avail FROM (SELECT 1 FROM _practice_eligible(v_user, p_topic_id, p_locale) LIMIT 3) s;
  RETURN jsonb_build_object('status', CASE WHEN v_avail >= 3 THEN 'Practice.available' ELSE 'Practice.not_enough' END);
END;
$function$;
DROP FUNCTION public.feed_public_quiz(text, text, text);
CREATE OR REPLACE FUNCTION public.feed_public_quiz(p_code text, p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_quiz uuid;
BEGIN
  SELECT f.share_quiz_id INTO v_quiz FROM share_quiz_table s JOIN feed_quiz_table f USING (share_quiz_id)
   WHERE s.share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND s.share_quiz_status = 'open' AND f.hidden_at IS NULL;
  IF v_quiz IS NULL THEN RETURN '{"status": "Feed.gone"}'; END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'card', _feed_public_card(v_quiz, 0, 0, p_locale),
    'answers', (SELECT jsonb_agg(jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note, 'correct', o.share_option_id, 'words', o.share_option_body) ORDER BY q.share_question_position)
                  FROM share_question_table q JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = v_quiz));
END $function$;
DROP FUNCTION public._practice_locale(uuid, text);
DROP FUNCTION public._feed_fill(int); DROP FUNCTION public._practice_taste(); DROP FUNCTION public._feed_taste_quiz(uuid, public.feed_quiz_table, numeric);
DROP FUNCTION public._feed_taste_subject(uuid, text, numeric); DROP FUNCTION public._subject_of(text, text); DROP FUNCTION public._find_subjects(text);
ALTER TABLE public.feed_quiz_table DROP COLUMN subject;
DROP TABLE public.feed_subject_taste_table; DROP TABLE public.subject_table;
REVOKE ALL ON FUNCTION public.feed_public(text, int), public.feed_public_quiz(text, text) FROM public;
GRANT EXECUTE ON FUNCTION public.feed_public(text, int), public.feed_public_quiz(text, text) TO anon, authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
