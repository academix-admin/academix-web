-- _feed_01_quiz_feed: the quiz feed (ACADEMIX_PLAN Part XI): one question a screen, picked for the person.
-- Sits on the shared-quiz engine (share_*): a feed quiz IS a shared quiz with a topic, a picture, a beat and a
-- language, so plays, comments and leaderboards already work. Free only; never touches paid games or their bank.
-- Every figure used for ranking is counted once per person, and rolled up each minute rather than on each tap.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pg_trgm SCHEMA extensions;

-- ---------------------------------------------------------------- tables
CREATE TABLE public.feed_topic_table (
  feed_topic   text PRIMARY KEY CHECK (feed_topic ~ '^[a-z]{2,20}$'),
  names        jsonb NOT NULL,             -- {"en": "Football", "fr": "Football"}
  words        text NOT NULL DEFAULT '',   -- other words people search with
  position     smallint NOT NULL,
  active       boolean NOT NULL DEFAULT true
);
CREATE TABLE public.feed_quiz_table (
  share_quiz_id uuid PRIMARY KEY REFERENCES public.share_quiz_table (share_quiz_id) ON DELETE CASCADE,
  feed_topic    text NOT NULL REFERENCES public.feed_topic_table (feed_topic),
  locale        text NOT NULL CHECK (locale ~ '^[a-z]{2}$'),
  scene         text NOT NULL CHECK (scene ~ '^[a-z]{2,20}$'),   -- a drawn picture both apps carry
  beat          text NOT NULL CHECK (beat ~ '^[a-z]{2,20}$'),
  maker         uuid NOT NULL,
  state_code    text,                      -- where it was made
  published_at  timestamptz NOT NULL DEFAULT now(),
  checked_at    timestamptz,               -- "Checked by Academix"
  checked_by    uuid,
  hidden_at     timestamptz,
  hidden_why    text,
  shows int NOT NULL DEFAULT 0, answers int NOT NULL DEFAULT 0, skips int NOT NULL DEFAULT 0, likes int NOT NULL DEFAULT 0,
  saves int NOT NULL DEFAULT 0, shares int NOT NULL DEFAULT 0, plays int NOT NULL DEFAULT 0, finishes int NOT NULL DEFAULT 0,
  quality       numeric NOT NULL DEFAULT 2.5
);
CREATE INDEX feed_quiz_best_idx ON public.feed_quiz_table (locale, quality DESC) WHERE hidden_at IS NULL;
CREATE INDEX feed_quiz_new_idx ON public.feed_quiz_table (locale, published_at DESC) WHERE hidden_at IS NULL;
CREATE INDEX feed_quiz_topic_idx ON public.feed_quiz_table (locale, feed_topic, quality DESC) WHERE hidden_at IS NULL;
CREATE INDEX feed_quiz_maker_idx ON public.feed_quiz_table (maker, published_at DESC);
CREATE TABLE public.feed_search_table (        -- apart, so counting likes each minute never rewrites the search index
  share_quiz_id uuid PRIMARY KEY REFERENCES public.feed_quiz_table (share_quiz_id) ON DELETE CASCADE,
  search_text   text NOT NULL
);
CREATE INDEX feed_search_idx ON public.feed_search_table USING gin (search_text extensions.gin_trgm_ops);
CREATE TABLE public.feed_seen_table (          -- what each person has been shown, once per question
  users_id uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  share_question_id uuid NOT NULL REFERENCES public.share_question_table (share_question_id) ON DELETE CASCADE,
  share_quiz_id uuid NOT NULL,
  seen_at timestamptz NOT NULL DEFAULT now(),
  share_option_id uuid,
  was_right boolean,
  answered_at timestamptz,
  PRIMARY KEY (users_id, share_question_id)
);
CREATE INDEX feed_seen_recent_idx ON public.feed_seen_table (users_id, seen_at DESC);
CREATE TABLE public.feed_taste_table (
  users_id uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  feed_topic text NOT NULL REFERENCES public.feed_topic_table (feed_topic),
  weight numeric NOT NULL DEFAULT 0 CHECK (weight BETWEEN -4 AND 10),
  picked boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (users_id, feed_topic)
);
CREATE TABLE public.feed_mark_table (          -- one of each per person and quiz: this is what stops one person pushing a quiz up
  users_id uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  share_quiz_id uuid NOT NULL REFERENCES public.feed_quiz_table (share_quiz_id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('like', 'save', 'share', 'play', 'hide', 'report')),
  state_code text,
  note text CHECK (char_length(note) <= 200),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (users_id, share_quiz_id, kind)
);
CREATE INDEX feed_mark_recent_idx ON public.feed_mark_table (created_at DESC) WHERE kind IN ('like', 'share', 'play');
CREATE INDEX feed_mark_quiz_idx ON public.feed_mark_table (share_quiz_id, kind);
CREATE TABLE public.feed_event_table (         -- a queue: _feed_roll() adds it up each minute and empties it
  event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  share_quiz_id uuid NOT NULL,
  share_question_id uuid,
  kind text NOT NULL,
  n smallint NOT NULL DEFAULT 1
);
CREATE TABLE public.feed_setting_table (one boolean PRIMARY KEY DEFAULT true CHECK (one), official uuid);

ALTER TABLE public.share_question_table
  ADD COLUMN share_question_note text CHECK (char_length(share_question_note) <= 240),
  ADD COLUMN feed_answers int NOT NULL DEFAULT 0,
  ADD COLUMN feed_rights int NOT NULL DEFAULT 0;
-- Which drafts the public has seen. The rollback leaves this column, so applying again finds it.
ALTER TABLE public.question_bank_draft_table ADD COLUMN IF NOT EXISTS bank_draft_feed text CHECK (bank_draft_feed IN ('good', 'used', 'no'));

DO $$ DECLARE t text; BEGIN
  FOREACH t IN ARRAY ARRAY['feed_topic_table', 'feed_quiz_table', 'feed_search_table', 'feed_seen_table', 'feed_taste_table', 'feed_mark_table', 'feed_event_table', 'feed_setting_table'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
  END LOOP;
END $$;

INSERT INTO public.feed_topic_table (feed_topic, names, words, position) VALUES
 ('football', '{"en":"Football","fr":"Football"}', 'ball soccer afcon super eagles world cup match player sport foot joueur', 1),
 ('music', '{"en":"Music","fr":"Musique"}', 'afrobeats afrobeat song artist beat dj guitar chanson artiste', 2),
 ('food', '{"en":"Food","fr":"Cuisine"}', 'cook cooking kitchen jollof soup egusi suya garri rice recipe plat riz', 3),
 ('nigeria', '{"en":"Nigeria","fr":"Nigeria"}', 'naija history independence government civic country lagos abuja flag histoire', 4),
 ('science', '{"en":"Science","fr":"Sciences"}', 'space planet sun body biology chemistry physics health corps espace', 5),
 ('skills', '{"en":"Everyday skills","fr":"Vie pratique"}', 'car driving road home repair bulb safety fix fire conduite maison', 6),
 ('nature', '{"en":"Nature","fr":"Nature"}', 'animals lion bird wild farm farming agriculture plant animaux ferme', 7),
 ('money', '{"en":"Money","fr":"Argent"}', 'naira business bank price profit interest saving economics commerce accounting marketing banque prix', 8),
 ('maths', '{"en":"Maths","fr":"Maths"}', 'mathematics number numbers sum algebra geometry calcul nombre', 9),
 ('words', '{"en":"Words","fr":"Mots"}', 'english language literature book books grammar spelling poem livre langue', 10),
 ('tech', '{"en":"Tech","fr":"Tech"}', 'computer phone internet app software code ordinateur telephone', 11),
 ('world', '{"en":"The world","fr":"Le monde"}', 'geography map country capital river africa continent travel carte pays', 12);

-- ---------------------------------------------------------------- helpers (private)
-- Lower case, no accents, no punctuation: what is stored to search in and what is searched with.
CREATE FUNCTION public._feed_plain(p text) RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $f$
  SELECT btrim(regexp_replace(translate(lower(coalesce(p, '')), 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿẹọṣ', 'aaaaaaceeeeiiiinooooouuuuyyeos'), '[^a-z0-9]+', ' ', 'g')) $f$;

-- Where the request comes from (a state or region code), when known. Never sent by the client.
CREATE FUNCTION public._feed_state() RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE h json; s text;
BEGIN
  h := nullif(current_setting('request.headers', true), '')::json;
  s := coalesce(h ->> 'cf-region-code', (SELECT r.state_code FROM resolve_ip_geo(btrim(split_part(h ->> 'x-forwarded-for', ',', 1))::inet) r));
  RETURN nullif(upper(s), '');
EXCEPTION WHEN others THEN RETURN NULL;
END $f$;

-- Interest in a topic moves a little with each thing a person does; the nearer the top, the smaller the step.
CREATE FUNCTION public._feed_taste(p_uid uuid, p_topic text, p_by numeric) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $f$
  INSERT INTO feed_taste_table AS t (users_id, feed_topic, weight) VALUES (p_uid, p_topic, greatest(-4, least(10, p_by)))
  ON CONFLICT (users_id, feed_topic) DO UPDATE SET updated_at = now(),
    weight = greatest(-4, least(10, t.weight + CASE WHEN p_by > 0 THEN p_by * (1 - greatest(t.weight, 0) / 10) ELSE p_by END)) $f$;

-- Every figure at once, from the queue. Cron, each minute; one run at a time.
CREATE INDEX share_attempt_started_idx ON public.share_attempt_table (share_attempt_started);
CREATE INDEX share_attempt_done_idx ON public.share_attempt_table (share_attempt_done) WHERE share_attempt_done IS NOT NULL;
CREATE FUNCTION public._feed_roll() RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_n int;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('feed_roll')) THEN RETURN 0; END IF;
  CREATE TEMP TABLE IF NOT EXISTS _feed_batch (share_quiz_id uuid, share_question_id uuid, kind text, n int) ON COMMIT DELETE ROWS;
  TRUNCATE _feed_batch;
  WITH gone AS (DELETE FROM feed_event_table WHERE event_id IN (SELECT event_id FROM feed_event_table ORDER BY event_id LIMIT 20000) RETURNING *)
  INSERT INTO _feed_batch SELECT share_quiz_id, share_question_id, kind, sum(n) FROM gone GROUP BY 1, 2, 3;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  UPDATE share_question_table q SET feed_answers = feed_answers + b.a, feed_rights = feed_rights + b.r
    FROM (SELECT share_question_id, coalesce(sum(n) FILTER (WHERE kind = 'answer'), 0) a, coalesce(sum(n) FILTER (WHERE kind = 'right'), 0) r
            FROM _feed_batch WHERE share_question_id IS NOT NULL GROUP BY 1) b WHERE q.share_question_id = b.share_question_id;
  -- One write per quiz. Rates, not totals, pulled to the average while few have seen it: a small maker's good quiz beats a
  -- big one's dull quiz. Whole-quiz plays are counted afresh for the quizzes in the batch and any just played from a link.
  WITH b AS (
    SELECT share_quiz_id, coalesce(sum(n) FILTER (WHERE kind = 'show'), 0)::int s, coalesce(sum(n) FILTER (WHERE kind = 'answer'), 0)::int a,
           coalesce(sum(n) FILTER (WHERE kind = 'skip'), 0)::int k, coalesce(sum(n) FILTER (WHERE kind = 'like'), 0)::int l,
           coalesce(sum(n) FILTER (WHERE kind = 'save'), 0)::int v, coalesce(sum(n) FILTER (WHERE kind = 'share'), 0)::int h
      FROM (SELECT share_quiz_id, kind, n FROM _feed_batch
            UNION ALL SELECT share_quiz_id, 'play', 0 FROM share_attempt_table WHERE share_attempt_started > now() - interval '3 minutes'
            UNION ALL SELECT share_quiz_id, 'play', 0 FROM share_attempt_table WHERE share_attempt_done > now() - interval '3 minutes') e GROUP BY 1),
  x AS (
    SELECT f.share_quiz_id, f.shows + b.s AS shows, f.answers + b.a AS answers, f.skips + b.k AS skips, greatest(0, f.likes + b.l) AS likes,
           greatest(0, f.saves + b.v) AS saves, f.shares + b.h AS shares, coalesce(p.plays, 0)::int AS plays, coalesce(p.done, 0)::int AS done
      FROM b JOIN feed_quiz_table f USING (share_quiz_id)
      LEFT JOIN LATERAL (SELECT count(*) plays, count(a.share_attempt_done) done FROM share_attempt_table a WHERE a.share_quiz_id = f.share_quiz_id) p ON true)
  UPDATE feed_quiz_table f SET shows = x.shows, answers = x.answers, skips = x.skips, likes = x.likes, saves = x.saves, shares = x.shares, plays = x.plays, finishes = x.done,
         quality = round((3.0 * (x.answers + 6.0) / (x.shows + 10) + 10.0 * (x.shares + 0.3) / (x.shows + 10) + 5.0 * (x.likes + 0.8) / (x.shows + 10)
                        + 1.5 * (x.done + 3.0) / (x.plays + 5) - 2.0 * (x.skips + 1.0) / (x.shows + 10))::numeric, 3)
    FROM x WHERE f.share_quiz_id = x.share_quiz_id;
  RETURN v_n;
END $f$;

-- One answer. Only the first counts; a missed one answered right later is remembered as known.
CREATE FUNCTION public._feed_answer(v_uid uuid, p_question uuid, p_option uuid) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;

-- What a phone did since it last asked: [{"q": question, "k": "show" | "skip" | "answer", "o": option}]. The phone marks an
-- answer at once (the question came with it; nothing in the feed can carry a prize) and sends it here in small batches, so a
-- weak network never holds the game up. The marking that counts is this one.
CREATE FUNCTION public._feed_take_events(p_uid uuid, p_events jsonb) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;

-- A quiz as the feed, search and lists show it. No answers in here.
CREATE FUNCTION public._feed_quiz_json(p_quiz uuid, p_uid uuid, p_locale text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT jsonb_build_object('id', f.share_quiz_id, 'code', s.share_quiz_code, 'title', s.share_quiz_title, 'topic', f.feed_topic,
    'topic_name', coalesce(t.names ->> p_locale, t.names ->> 'en'), 'scene', f.scene, 'beat', f.beat, 'checked', f.checked_at IS NOT NULL,
    'questions', (SELECT count(*) FROM share_question_table q WHERE q.share_quiz_id = f.share_quiz_id),
    'likes', f.likes, 'plays', f.plays, 'finish', CASE WHEN f.plays >= 10 THEN round(100.0 * f.finishes / f.plays)::int END,
    'comments', (SELECT count(*) FROM share_comment_table c WHERE c.share_quiz_id = f.share_quiz_id AND c.share_comment_hidden IS NULL),
    'maker', jsonb_build_object('id', f.maker, 'username', u.users_username, 'name', u.users_names, 'image', u.users_image,
      'official', f.maker = (SELECT official FROM feed_setting_table), 'me', f.maker = p_uid,
      'following', EXISTS (SELECT 1 FROM users_followers_table w WHERE w.users_id = p_uid AND w.users_creator_id = f.maker)),
    'liked', EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = p_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind = 'like'),
    'saved', EXISTS (SELECT 1 FROM feed_mark_table m WHERE m.users_id = p_uid AND m.share_quiz_id = f.share_quiz_id AND m.kind = 'save'),
    'played', EXISTS (SELECT 1 FROM share_attempt_table a WHERE a.share_attempt_player = p_uid AND a.share_quiz_id = f.share_quiz_id AND a.share_attempt_done IS NOT NULL))
  FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) JOIN users_table u ON u.users_id = f.maker JOIN feed_topic_table t ON t.feed_topic = f.feed_topic
  WHERE f.share_quiz_id = p_quiz $f$;

-- Writing a quiz's rows, shared by share_create_quiz (5 questions or more) and feed_make (1 or more).
CREATE FUNCTION public._share_insert_quiz(p_owner uuid, p_title text, p_questions jsonb, p_seconds int, p_group uuid, p_min int)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_title text := btrim(coalesce(p_title, '')); v_quiz uuid; v_code text; v_q jsonb; v_o jsonb; v_qid uuid; v_qpos int := 0; v_opos int; v_right int;
BEGIN
  -- Check everything before writing anything.
  IF char_length(v_title) NOT BETWEEN 3 AND 80 OR coalesce(p_seconds, 0) NOT BETWEEN 10 AND 60 OR jsonb_typeof(p_questions) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'share_invalid_quiz';
  END IF;
  IF jsonb_array_length(p_questions) NOT BETWEEN p_min AND 10 THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
  FOR v_q IN SELECT * FROM jsonb_array_elements(p_questions) LOOP
    IF char_length(btrim(coalesce(v_q ->> 'body', ''))) NOT BETWEEN 1 AND 160 OR char_length(coalesce(v_q ->> 'note', '')) > 240
       OR jsonb_typeof(v_q -> 'options') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
    IF jsonb_array_length(v_q -> 'options') NOT BETWEEN 2 AND 4 THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
    v_right := 0;
    FOR v_o IN SELECT * FROM jsonb_array_elements(v_q -> 'options') LOOP
      IF char_length(btrim(coalesce(v_o ->> 'body', ''))) NOT BETWEEN 1 AND 80 THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
      IF coalesce((v_o ->> 'correct')::boolean, false) THEN v_right := v_right + 1; END IF;
    END LOOP;
    IF v_right <> 1 THEN RAISE EXCEPTION 'share_invalid_quiz'; END IF;
  END LOOP;

  v_code := public._share_new_code();
  INSERT INTO public.share_quiz_table (share_quiz_code, share_quiz_owner, share_quiz_title, share_quiz_seconds, share_group_id)
  VALUES (v_code, p_owner, v_title, p_seconds, p_group) RETURNING share_quiz_id INTO v_quiz;
  FOR v_q IN SELECT * FROM jsonb_array_elements(p_questions) LOOP
    v_qpos := v_qpos + 1;
    INSERT INTO public.share_question_table (share_quiz_id, share_question_position, share_question_body, share_question_note)
    VALUES (v_quiz, v_qpos, btrim(v_q ->> 'body'), nullif(btrim(coalesce(v_q ->> 'note', '')), '')) RETURNING share_question_id INTO v_qid;
    v_opos := 0;
    FOR v_o IN SELECT * FROM jsonb_array_elements(v_q -> 'options') LOOP
      v_opos := v_opos + 1;
      INSERT INTO public.share_option_table (share_question_id, share_option_position, share_option_body, share_option_is_correct)
      VALUES (v_qid, v_opos, btrim(v_o ->> 'body'), coalesce((v_o ->> 'correct')::boolean, false));
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('quiz_id', v_quiz, 'code', v_code);
END $f$;

-- As before (_try_02, _hosts_01), its writing now in _share_insert_quiz.
CREATE OR REPLACE FUNCTION public.share_create_quiz(p_title text, p_questions jsonb, p_seconds integer DEFAULT 20, p_group_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  -- _try_01: a guest may make quizzes too (3 a day); an account needs its profile.
  IF v_uid IS NULL OR (NOT public.is_guest() AND NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid)) THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  IF (SELECT count(*) FROM public.share_quiz_table
       WHERE share_quiz_owner = v_uid AND share_quiz_created_at > now() - interval '1 day') >= (CASE WHEN public.is_guest() THEN 3 ELSE 10 END) THEN
    RAISE EXCEPTION 'share_quiz_limit';
  END IF;
  -- _hosts_01: a quiz for a group is made by the group's owner.
  IF p_group_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.share_group_table WHERE share_group_id = p_group_id AND share_group_owner = v_uid AND share_group_closed_at IS NULL) THEN
    RAISE EXCEPTION 'share_group_not_yours';
  END IF;
  -- _try_02: a guest's first quiz is free to try; the next one asks them to sign up.
  IF public.is_guest() AND EXISTS (SELECT 1 FROM public.share_quiz_table WHERE share_quiz_owner = v_uid) THEN
    RAISE EXCEPTION 'share_sign_up_to_continue';
  END IF;
  RETURN public._share_insert_quiz(v_uid, p_title, p_questions, p_seconds, p_group_id, 5);
END $function$;

-- Puts a quiz in the feed. A picture and a beat are not optional (owner, 25 Dec).
CREATE FUNCTION public._feed_put(p_quiz uuid, p_maker uuid, p_topic text, p_scene text, p_beat text, p_locale text, p_state text) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM feed_topic_table WHERE feed_topic = p_topic AND active) THEN RAISE EXCEPTION 'feed_topic_needed'; END IF;
  IF coalesce(p_scene, '') !~ '^[a-z]{2,20}$' THEN RAISE EXCEPTION 'feed_picture_needed'; END IF;
  IF coalesce(p_beat, '') !~ '^[a-z]{2,20}$' THEN RAISE EXCEPTION 'feed_beat_needed'; END IF;
  -- The feed shows the answers one by one, so a quiz with a prize can't be in it.
  IF EXISTS (SELECT 1 FROM share_reward_table WHERE share_quiz_id = p_quiz) THEN RAISE EXCEPTION 'feed_has_reward'; END IF;
  INSERT INTO feed_quiz_table (share_quiz_id, feed_topic, locale, scene, beat, maker, state_code)
  VALUES (p_quiz, p_topic, lower(left(coalesce(p_locale, 'en'), 2)), p_scene, p_beat, p_maker, p_state);
  INSERT INTO feed_search_table (share_quiz_id, search_text)
  SELECT p_quiz, left(_feed_plain(concat_ws(' ', s.share_quiz_title, t.names ->> 'en', t.names ->> 'fr', t.words, u.users_names, u.users_username,
           (SELECT string_agg(q.share_question_body || ' ' || o.share_option_body, ' ') FROM share_question_table q
              JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = p_quiz))), 4000)
    FROM share_quiz_table s JOIN users_table u ON u.users_id = p_maker JOIN feed_topic_table t ON t.feed_topic = p_topic WHERE s.share_quiz_id = p_quiz;
END $f$;
CREATE FUNCTION public._feed_no_reward() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF EXISTS (SELECT 1 FROM feed_quiz_table WHERE share_quiz_id = NEW.share_quiz_id) THEN RAISE EXCEPTION 'feed_has_no_reward'; END IF;
  RETURN NEW;
END $f$;
CREATE TRIGGER feed_no_reward BEFORE INSERT ON public.share_reward_table FOR EACH ROW EXECUTE FUNCTION public._feed_no_reward();

-- ---------------------------------------------------------------- what the apps call (accounts only)
-- The things a person can like, with their own picks.
CREATE FUNCTION public.feed_topics(p_locale text DEFAULT 'en') RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account();
BEGIN
  RETURN jsonb_build_object('status', 'Feed.ok', 'chosen', EXISTS (SELECT 1 FROM feed_taste_table WHERE users_id = v_uid AND picked),
    'topics', (SELECT jsonb_agg(jsonb_build_object('key', t.feed_topic, 'name', coalesce(t.names ->> p_locale, t.names ->> 'en'), 'picked', coalesce(w.picked, false),
        'weight', coalesce(w.weight, 0)) ORDER BY t.position) FROM feed_topic_table t LEFT JOIN feed_taste_table w ON w.feed_topic = t.feed_topic AND w.users_id = v_uid WHERE t.active));
END $f$;

CREATE FUNCTION public.feed_pick(p_topics text[]) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account();
BEGIN
  IF coalesce(cardinality(p_topics), 0) NOT BETWEEN 1 AND 40 THEN RETURN jsonb_build_object('status', 'Feed.pick_some'); END IF;
  -- Letting go of a pick lets go of its interest too; a new pick starts at 3.
  UPDATE feed_taste_table SET picked = false, weight = least(weight, 0), updated_at = now() WHERE users_id = v_uid AND picked AND NOT feed_topic = ANY (p_topics);
  INSERT INTO feed_taste_table AS t (users_id, feed_topic, weight, picked) SELECT v_uid, feed_topic, 3, true FROM feed_topic_table WHERE active AND feed_topic = ANY (p_topics)
  ON CONFLICT (users_id, feed_topic) DO UPDATE SET picked = true, weight = greatest(t.weight, 3), updated_at = now();
  RETURN jsonb_build_object('status', 'Feed.ok');
END $f$;

-- The next screens. p_mode: 'you' or 'following'. p_have: question ids the phone already holds. p_first: open on this quiz.
CREATE FUNCTION public.feed_next(p_locale text DEFAULT 'en', p_mode text DEFAULT 'you', p_have uuid[] DEFAULT '{}', p_events jsonb DEFAULT '[]', p_first uuid DEFAULT NULL, p_limit int DEFAULT 6)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;

CREATE FUNCTION public.feed_sync(p_events jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN PERFORM _feed_take_events(_share_account(), p_events); RETURN '{"status": "Feed.ok"}'; END $f$;

-- A whole quiz to play: what it is, and each question's answer and note. Its clock and score are share_start / share_answer.
CREATE FUNCTION public.feed_open(p_quiz uuid, p_locale text DEFAULT 'en') RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account();
BEGIN
  IF NOT EXISTS (SELECT 1 FROM feed_quiz_table WHERE share_quiz_id = p_quiz AND hidden_at IS NULL) THEN RETURN '{"status": "Feed.gone"}'; END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'quiz', _feed_quiz_json(p_quiz, v_uid, lower(left(p_locale, 2))),
    'answers', (SELECT jsonb_agg(jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note, 'correct', o.share_option_id, 'words', o.share_option_body) ORDER BY q.share_question_position)
                  FROM share_question_table q JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = p_quiz));
END $f$;

-- Like, save, share, play the whole quiz, not interested, report. Counted once per person.
CREATE FUNCTION public.feed_mark(p_quiz uuid, p_kind text, p_on boolean DEFAULT true, p_note text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;

-- Post a free public quiz. Anyone with an account; its answers are the maker's own responsibility.
CREATE FUNCTION public.feed_make(p_title text, p_questions jsonb, p_topic text, p_scene text, p_beat text, p_locale text DEFAULT 'en', p_seconds int DEFAULT 20) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account(); v jsonb;
BEGIN
  IF (SELECT count(*) FROM share_quiz_table WHERE share_quiz_owner = v_uid AND share_quiz_created_at > now() - interval '1 day') >= 10 THEN RAISE EXCEPTION 'share_quiz_limit'; END IF;
  v := _share_insert_quiz(v_uid, p_title, p_questions, p_seconds, NULL, 1);
  PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_uid, p_topic, p_scene, p_beat, p_locale, _feed_state());
  RETURN v || jsonb_build_object('status', 'Feed.ok');
END $f$;

-- Out of the feed; the quiz and its link stay.
CREATE FUNCTION public.feed_take_down(p_quiz uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account();
BEGIN
  UPDATE feed_quiz_table SET hidden_at = now(), hidden_why = CASE WHEN maker = v_uid THEN 'maker' ELSE 'examiner' END
   WHERE share_quiz_id = p_quiz AND hidden_at IS NULL AND (maker = v_uid OR _is_examiner(v_uid));
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Feed.ok' ELSE 'Feed.gone' END);
END $f$;

-- Search: quizzes and people, spelling forgiven. With no text: what is rising where you are.
CREATE FUNCTION public.feed_search(p_locale text DEFAULT 'en', p_text text DEFAULT '', p_limit int DEFAULT 12) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'extensions' AS $f$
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
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', x.users_id, 'username', x.users_username, 'name', x.users_names, 'image', x.users_image, 'quizzes', x.n,
           'following', EXISTS (SELECT 1 FROM users_followers_table w WHERE w.users_id = v_uid AND w.users_creator_id = x.users_id)) ORDER BY x.o DESC, x.n DESC), '[]') INTO v_people
    FROM (SELECT u.users_id, u.users_username, u.users_names, u.users_image, m.n, (SELECT min(word_similarity(w, _feed_plain(u.users_names || ' ' || u.users_username))) FROM unnest(v_words) w) AS o
            FROM (SELECT maker, count(*) n FROM feed_quiz_table WHERE hidden_at IS NULL GROUP BY 1) m JOIN users_table u ON u.users_id = m.maker WHERE u.users_id <> v_uid ORDER BY o DESC LIMIT 5) x
   WHERE x.o >= 0.6;
  RETURN jsonb_build_object('status', 'Feed.ok', 'rising', false, 'quizzes', v_quizzes, 'people', v_people);
END $f$;

-- Lists of quizzes: 'saved', 'mine', or one maker's ('maker', p_maker).
CREATE FUNCTION public.feed_list(p_locale text DEFAULT 'en', p_kind text DEFAULT 'saved', p_maker uuid DEFAULT NULL, p_before timestamptz DEFAULT NULL) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account(); v_rows jsonb; v_last timestamptz;
BEGIN
  SELECT coalesce(jsonb_agg(_feed_quiz_json(x.share_quiz_id, v_uid, lower(left(p_locale, 2))) ORDER BY x.at DESC), '[]'), min(x.at) INTO v_rows, v_last FROM (
    SELECT f.share_quiz_id, CASE WHEN p_kind = 'saved' THEN m.created_at ELSE f.published_at END AS at
      FROM feed_quiz_table f LEFT JOIN feed_mark_table m ON m.share_quiz_id = f.share_quiz_id AND m.users_id = v_uid AND m.kind = 'save'
     WHERE f.hidden_at IS NULL AND CASE p_kind WHEN 'saved' THEN m.users_id IS NOT NULL WHEN 'mine' THEN f.maker = v_uid ELSE f.maker = p_maker END
       AND (p_before IS NULL OR CASE WHEN p_kind = 'saved' THEN m.created_at ELSE f.published_at END < p_before)
     ORDER BY 2 DESC LIMIT 20) x;
  RETURN jsonb_build_object('status', 'Feed.ok', 'quizzes', v_rows, 'before', CASE WHEN jsonb_array_length(v_rows) = 20 THEN v_last END);
END $f$;

-- ---------------------------------------------------------------- filling it: a person looks at a drafted question, one tap each
-- Examiners. Drafts both judges passed, not yet used anywhere and not in the paid spot-check sample.
CREATE FUNCTION public.feed_check_queue(p_topic text DEFAULT NULL, p_limit int DEFAULT 20) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Feed.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Feed.ok',
    'ready', (SELECT official IS NOT NULL FROM feed_setting_table),
    'live', (SELECT coalesce(jsonb_object_agg(feed_topic, n), '{}') FROM (SELECT feed_topic, count(*) n FROM feed_quiz_table WHERE hidden_at IS NULL GROUP BY 1) x),
    'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.bank_draft_id, 'topic', x.k, 'subject', x.bank_topic_name, 'question', x.bank_draft_question, 'options', x.bank_draft_options, 'note', x.bank_draft_explanation))
      FROM (SELECT d.*, t.bank_topic_name, _feed_topic_of(t.bank_topic_name) AS k FROM question_bank_draft_table d JOIN question_bank_topic_table t USING (bank_topic_id)
             WHERE d.bank_draft_passed AND d.bank_draft_review = 'waiting' AND NOT d.bank_draft_sample AND d.bank_draft_feed IS NULL AND d.bank_draft_published_question_id IS NULL
               AND char_length(d.bank_draft_question) <= 110 AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(d.bank_draft_options) o WHERE char_length(o ->> 'text') > 40)
               AND (p_topic IS NULL OR _feed_topic_of(t.bank_topic_name) = p_topic)
             ORDER BY CASE d.bank_draft_difficulty WHEN 'easy' THEN 0 WHEN 'medium' THEN 1 ELSE 2 END, d.bank_draft_id LIMIT greatest(1, least(coalesce(p_limit, 20), 50))) x), '[]'));
END $f$;
CREATE FUNCTION public._feed_topic_of(p_subject text) RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $f$
  SELECT CASE WHEN p_subject IN ('Physics', 'Chemistry', 'Biology', 'Health Education') THEN 'science' WHEN p_subject IN ('Mathematics', 'Further Mathematics') THEN 'maths'
    WHEN p_subject IN ('History', 'Government', 'Civic Education') THEN 'nigeria' WHEN p_subject IN ('Economics', 'Commerce', 'Financial Accounting', 'Marketing') THEN 'money'
    WHEN p_subject IN ('English Language', 'Literature in English') THEN 'words' WHEN p_subject = 'Computer Studies' THEN 'tech' WHEN p_subject = 'Agricultural Science' THEN 'nature'
    ELSE 'world' END $f$;

-- Good or not. Five good ones in a subject become a quiz by Academix, with the shield.
CREATE FUNCTION public.feed_check_decide(p_draft uuid, p_good boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := auth.uid(); v_owner uuid; t question_bank_topic_table; v_topic text; v_ids uuid[]; v_q jsonb; v jsonb; v_n int;
BEGIN
  IF NOT _is_examiner(v_uid) THEN RETURN jsonb_build_object('status', 'Feed.not_allowed'); END IF;
  SELECT official INTO v_owner FROM feed_setting_table;
  IF v_owner IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_official'); END IF;
  UPDATE question_bank_draft_table SET bank_draft_feed = CASE WHEN p_good THEN 'good' ELSE 'no' END, bank_draft_reviewed_by = v_uid, bank_draft_reviewed_at = now()
   WHERE bank_draft_id = p_draft AND bank_draft_feed IS NULL AND bank_draft_passed AND bank_draft_review = 'waiting' AND NOT bank_draft_sample AND bank_draft_published_question_id IS NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Feed.gone'); END IF;
  SELECT x.* INTO t FROM question_bank_topic_table x JOIN question_bank_draft_table d USING (bank_topic_id) WHERE d.bank_draft_id = p_draft FOR UPDATE OF x;
  SELECT array_agg(bank_draft_id), jsonb_agg(jsonb_build_object('body', bank_draft_question, 'note', left(bank_draft_explanation, 240),
           'options', (SELECT jsonb_agg(jsonb_build_object('body', o ->> 'text', 'correct', (o ->> 'correct')::boolean)) FROM jsonb_array_elements(bank_draft_options) o)))
    INTO v_ids, v_q FROM (SELECT * FROM question_bank_draft_table WHERE bank_topic_id = t.bank_topic_id AND bank_draft_feed = 'good' ORDER BY bank_draft_reviewed_at LIMIT 5) g;
  IF coalesce(cardinality(v_ids), 0) < 5 THEN RETURN jsonb_build_object('status', 'Feed.ok', 'good', coalesce(cardinality(v_ids), 0), 'posted', false); END IF;
  v_topic := _feed_topic_of(t.bank_topic_name);
  SELECT count(*) + 1 INTO v_n FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) WHERE f.maker = v_owner AND s.share_quiz_title LIKE t.bank_topic_name || ' %';
  v := _share_insert_quiz(v_owner, t.bank_topic_name || ' ' || v_n, v_q, 20, NULL, 5);
  PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_owner, v_topic, v_topic, v_topic, 'en', NULL);
  UPDATE feed_quiz_table SET checked_at = now(), checked_by = v_uid WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;
  UPDATE question_bank_draft_table SET bank_draft_feed = 'used' WHERE bank_draft_id = ANY (v_ids);
  RETURN jsonb_build_object('status', 'Feed.ok', 'good', 0, 'posted', true, 'quiz', v ->> 'quiz_id');
END $f$;

-- A question the public has seen can never be a paid one: the paid bank refuses anything the feed has looked at.
CREATE FUNCTION public._feed_not_paid() RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $f$
BEGIN
  IF NEW.bank_draft_published_question_id IS NOT NULL AND NEW.bank_draft_feed IS NOT NULL AND OLD.bank_draft_published_question_id IS NULL THEN
    RAISE EXCEPTION 'feed_not_paid: this question is for the free feed' USING errcode = '42501';
  END IF;
  RETURN NEW;
END $f$;
CREATE TRIGGER feed_not_paid BEFORE UPDATE ON public.question_bank_draft_table FOR EACH ROW EXECUTE FUNCTION public._feed_not_paid();
DO $$   -- bank_publish skips them (the trigger above is the second lock)
DECLARE v_def text := replace(pg_get_functiondef('public.bank_publish(uuid,uuid,boolean,numeric)'::regprocedure), chr(13), '');
BEGIN
  IF v_def NOT LIKE '%AND bank_draft_passed%' THEN RAISE EXCEPTION 'bank_publish is not the version this migration knows; stop and look'; END IF;
  EXECUTE regexp_replace(v_def, 'AND bank_draft_passed', 'AND bank_draft_feed IS NULL AND bank_draft_passed');
END $$;

-- The account that posts for Academix. Service role, once.
CREATE FUNCTION public.feed_set_official(p_username text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v uuid := (SELECT users_id FROM users_table WHERE users_username = p_username);
BEGIN
  IF v IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_such_person'); END IF;
  INSERT INTO feed_setting_table (official) VALUES (v) ON CONFLICT (one) DO UPDATE SET official = excluded.official;
  RETURN jsonb_build_object('status', 'Feed.ok');
END $f$;
INSERT INTO public.feed_setting_table (official) VALUES (NULL);

-- ---------------------------------------------------------------- who may call what
DO $$ DECLARE f record; BEGIN
  FOR f IN SELECT p.oid::regprocedure AS sig, p.proname FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND (p.proname ~ '^_?feed_' OR p.proname = '_share_insert_quiz') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', f.sig);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', f.sig);
    IF f.proname IN ('feed_topics', 'feed_pick', 'feed_next', 'feed_sync', 'feed_open', 'feed_mark', 'feed_make', 'feed_take_down', 'feed_search', 'feed_list', 'feed_check_queue', 'feed_check_decide') THEN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f.sig);
    END IF;
  END LOOP;
END $$;
SELECT cron.schedule('feed-roll', '* * * * *', 'SELECT public._feed_roll()');
COMMIT;
