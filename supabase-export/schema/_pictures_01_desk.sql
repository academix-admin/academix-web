-- _pictures_01: pictures and beats that fit, never the same twice, and a staff page to change any of them. Owner, 28 Dec 2026:
-- "we cannot have user reuse images and sound and sometimes not even align with content they want".
--   1. A quiz keeps the exact picture and beat it was posted with, as short codes (`trophy-0k`, `music-0c`; the website's
--      src/lib/pictures/looks.ts reads them). Quizzes with only their family (`football`) stay valid and are not touched.
--   2. The same exact picture is never on two quizzes of one maker, nor on two quizzes of the same month: the same drawing is
--      dressed the next free way (64 each) instead. Nobody is refused.
--   3. picture_desk_table: what staff chose for a place on the website, or for a topic's words. Each choice is a new row, the
--      newest counts, nothing is changed or deleted; so "undo" and "who did this" are always there.
-- Rollback: _pictures_01_desk.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
ALTER TABLE public.feed_quiz_table DROP CONSTRAINT IF EXISTS feed_quiz_table_scene_check, DROP CONSTRAINT IF EXISTS feed_quiz_table_beat_check,
  ADD CONSTRAINT feed_quiz_table_scene_check CHECK (scene ~ '^[a-z]{2,20}(-[0-9a-z]{2})?$'),
  ADD CONSTRAINT feed_quiz_table_beat_check CHECK (beat ~ '^[a-z]{2,20}(-[0-9a-z]{2})?$');
CREATE INDEX IF NOT EXISTS feed_quiz_scene_idx ON public.feed_quiz_table (scene, published_at DESC);

/* The next free way to dress this drawing: not on another quiz of this maker, nor on any quiz of the last 30 days. */
CREATE OR REPLACE FUNCTION public._feed_free_scene(p_maker uuid, p_scene text) RETURNS text LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  WITH d AS (SELECT '0123456789abcdefghijklmnopqrstuvwxyz'::text AS digits, split_part(p_scene, '-', 1) AS part, split_part(p_scene, '-', 2) AS way),
  n AS (SELECT part, digits, (strpos(digits, left(way, 1)) - 1) * 36 + strpos(digits, right(way, 1)) - 1 AS first FROM d WHERE way <> ''),
  tries AS (SELECT i, part || '-' || substr(digits, w / 36 + 1, 1) || substr(digits, w % 36 + 1, 1) AS code FROM n, generate_series(0, 63) i, LATERAL (SELECT (first + i) % 64 AS w) x)
  SELECT coalesce((SELECT code FROM tries t WHERE NOT EXISTS (SELECT 1 FROM feed_quiz_table f WHERE f.scene = t.code AND (f.maker = p_maker OR f.published_at > now() - interval '30 days')) ORDER BY i LIMIT 1), p_scene) $$;
REVOKE ALL ON FUNCTION public._feed_free_scene(uuid, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._feed_put(p_quiz uuid, p_maker uuid, p_topic text, p_scene text, p_beat text, p_locale text, p_state text)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $function$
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

CREATE TABLE IF NOT EXISTS public.picture_desk_table (
  choice_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kind text NOT NULL CHECK (kind IN ('place', 'word')),
  key text NOT NULL CHECK (char_length(key) BETWEEN 2 AND 80),
  -- A drawing's code or a picture staff added. NULL: back to the one that comes with Academix.
  picture text CHECK (picture ~ '^[a-z]{2,20}(-[0-9a-z]{2})?$' OR picture ~ '^https://iewqfmkngcgayxbbnpiz[.]supabase[.]co/storage/v1/object/public/pictures/[0-9a-f-]{36}/[0-9a-f-]{36}[.](jpg|webp|png)$'),
  beat text CHECK (beat ~ '^[a-z]{2,20}-[0-9a-z]{2}$'),
  set_by uuid NOT NULL REFERENCES public.users_table(users_id),
  set_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS picture_desk_newest_idx ON public.picture_desk_table (kind, key, choice_id DESC);
CREATE INDEX IF NOT EXISTS picture_desk_by_idx ON public.picture_desk_table (set_by);
ALTER TABLE public.picture_desk_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.picture_desk_table FROM PUBLIC, anon, authenticated;

/* What everybody sees: the newest choice of each place and word. Read through the website's shared lists. */
CREATE OR REPLACE FUNCTION public.picture_desk_public() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  WITH newest AS (SELECT DISTINCT ON (kind, key) kind, key, picture, beat FROM picture_desk_table ORDER BY kind, key, choice_id DESC)
  SELECT jsonb_build_object(
    'places', coalesce((SELECT jsonb_object_agg(key, picture) FROM newest WHERE kind = 'place' AND picture IS NOT NULL), '{}'),
    'words', coalesce((SELECT jsonb_agg(jsonb_build_object('w', key, 'p', picture, 'b', beat) ORDER BY key) FROM newest WHERE kind = 'word' AND (picture IS NOT NULL OR beat IS NOT NULL)), '[]')) $$;

/* The staff page: every choice in force with who made it, the newest quizzes (to see what wears what, and what no drawing fits), and the topics. */
CREATE OR REPLACE FUNCTION public.picture_desk(p_locale text DEFAULT 'en') RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'extensions' AS $$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Pictures.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Pictures.ok',
    'chosen', coalesce((SELECT jsonb_agg(jsonb_build_object('kind', n.kind, 'key', n.key, 'picture', n.picture, 'beat', n.beat, 'by', u.users_username, 'at', n.set_at) ORDER BY n.choice_id DESC)
      FROM (SELECT DISTINCT ON (kind, key) * FROM picture_desk_table ORDER BY kind, key, choice_id DESC) n JOIN users_table u ON u.users_id = n.set_by), '[]'),
    'topics', coalesce((SELECT jsonb_agg(x.name ORDER BY x.name) FROM (SELECT DISTINCT (SELECT translation FROM translate(t.topics_identity, p_locale)) AS name FROM topics_table t WHERE t.topics_visible LIMIT 1000) x WHERE x.name IS NOT NULL), '[]'),
    'quizzes', coalesce((SELECT jsonb_agg(jsonb_build_object('id', f.share_quiz_id, 'title', s.share_quiz_title, 'topic', f.feed_topic, 'scene', f.scene, 'beat', f.beat) ORDER BY f.published_at DESC)
      FROM (SELECT * FROM feed_quiz_table WHERE hidden_at IS NULL ORDER BY published_at DESC LIMIT 300) f JOIN share_quiz_table s USING (share_quiz_id)), '[]'));
END $$;

/* One choice. No picture and no beat puts back what comes with Academix. Undo is choosing what was there before: `was` says what. */
CREATE OR REPLACE FUNCTION public.picture_desk_set(p_kind text, p_key text, p_picture text DEFAULT NULL, p_beat text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_uid uuid := auth.uid(); v_key text := lower(btrim(p_key)); v_old picture_desk_table;
BEGIN
  IF NOT _is_examiner(v_uid) THEN RETURN '{"status": "Pictures.not_allowed"}'; END IF;
  IF p_kind IS NULL OR p_kind NOT IN ('place', 'word') OR v_key IS NULL OR char_length(v_key) NOT BETWEEN 2 AND 80 THEN RETURN '{"status": "Pictures.bad"}'; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('picture_desk:' || p_kind || ':' || v_key));
  SELECT * INTO v_old FROM picture_desk_table WHERE kind = p_kind AND key = v_key ORDER BY choice_id DESC LIMIT 1;
  IF v_old.picture IS DISTINCT FROM p_picture OR v_old.beat IS DISTINCT FROM p_beat THEN
    INSERT INTO picture_desk_table (kind, key, picture, beat, set_by) VALUES (p_kind, v_key, p_picture, p_beat, v_uid);
  END IF;
  RETURN jsonb_build_object('status', 'Pictures.ok', 'was', jsonb_build_object('picture', v_old.picture, 'beat', v_old.beat));
EXCEPTION WHEN check_violation THEN RETURN '{"status": "Pictures.bad"}';
END $$;
REVOKE ALL ON FUNCTION public.picture_desk_public(), public.picture_desk(text), public.picture_desk_set(text, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.picture_desk_public() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.picture_desk(text), public.picture_desk_set(text, text, text, text) TO authenticated;
COMMIT;
