-- _public_01 (26 Dec 2026): the quiz feed for people with no account, and a maker's page that never counts the bank.
--   feed_public(locale, page)        20 cards, the same for everyone that minute, so the web server can keep the answer and serve a
--                                    million people from one question to the database a minute. No session, nothing written.
--   feed_public_quiz(code, locale)   one feed quiz by its link: its first card, and its answers for marking.
--   topic_count_table, maker_count_table + _count_roll()   counts kept ready, every 10 minutes and only when something changed.
-- Rollback: _public_01_feed_and_counts.rollback.sql. Check: .test.sql
BEGIN;
SET LOCAL lock_timeout = '5s';

/* ---------- counts kept ready ---------- */
CREATE TABLE public.topic_count_table (topics_id uuid PRIMARY KEY REFERENCES public.topics_table ON DELETE CASCADE, n int NOT NULL, good int NOT NULL, practice int NOT NULL);
CREATE TABLE public.maker_count_table (users_id uuid PRIMARY KEY REFERENCES public.users_table ON DELETE CASCADE, approved int NOT NULL DEFAULT 0, plays int NOT NULL DEFAULT 0, followers int NOT NULL DEFAULT 0);
CREATE TABLE public.count_roll_table (one boolean PRIMARY KEY DEFAULT true CHECK (one), seen text, rolled_at timestamptz);
INSERT INTO public.count_roll_table DEFAULT VALUES;
ALTER TABLE public.topic_count_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.maker_count_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.count_roll_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.topic_count_table, public.maker_count_table, public.count_roll_table FROM anon, authenticated;

CREATE FUNCTION public._count_roll(p_force boolean DEFAULT false) RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
-- One pass over the bank, in the background, only when questions, follows or answers changed since the last one.
DECLARE v_seen text;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('count_roll')) THEN RETURN 'busy'; END IF;
  SELECT string_agg(relname || (n_tup_ins + n_tup_upd + n_tup_del), ',' ORDER BY relname) INTO v_seen FROM pg_stat_user_tables
   WHERE schemaname = 'public' AND relname IN ('questions_table', 'users_followers_table', 'question_tracker_table');
  IF NOT p_force AND v_seen IS NOT DISTINCT FROM (SELECT seen FROM count_roll_table) THEN RETURN 'nothing new'; END IF;

  INSERT INTO topic_count_table AS k (topics_id, n, good, practice)
  SELECT q.topics_id, count(*), count(*) FILTER (WHERE q.approval_status @? '$.* ? (@ == "Approval.approved")'),
         count(*) FILTER (WHERE q.approval_status @? '$.* ? (@ == "Approval.approved")' AND q.questions_bank = 'practice')
    FROM questions_table q JOIN topics_table t USING (topics_id) GROUP BY 1
  ON CONFLICT (topics_id) DO UPDATE SET n = EXCLUDED.n, good = EXCLUDED.good, practice = EXCLUDED.practice
    WHERE (k.n, k.good, k.practice) IS DISTINCT FROM (EXCLUDED.n, EXCLUDED.good, EXCLUDED.practice);
  DELETE FROM topic_count_table k WHERE NOT EXISTS (SELECT 1 FROM questions_table q WHERE q.topics_id = k.topics_id);

  WITH a AS (SELECT c.value AS id, count(DISTINCT q.questions_id) AS n FROM questions_table q CROSS JOIN LATERAL jsonb_each_text(q.questions_created_by) c
              WHERE q.approval_status @? '$.* ? (@ == "Approval.approved")' GROUP BY 1),
       f AS (SELECT users_creator_id::text AS id, count(*) AS n FROM users_followers_table GROUP BY 1)
  INSERT INTO maker_count_table AS m (users_id, approved, followers)
  SELECT u.users_id, coalesce(a.n, 0), coalesce(f.n, 0) FROM a FULL JOIN f USING (id) JOIN users_table u ON u.users_id::text = id
  ON CONFLICT (users_id) DO UPDATE SET approved = EXCLUDED.approved, followers = EXCLUDED.followers
    WHERE (m.approved, m.followers) IS DISTINCT FROM (EXCLUDED.approved, EXCLUDED.followers);
  UPDATE maker_count_table m SET approved = 0 WHERE approved > 0 AND NOT EXISTS (SELECT 1 FROM questions_table q WHERE q.questions_created_by @? format('$.* ? (@ == %s)', to_json(m.users_id::text))::jsonpath);

  -- Times their questions were answered: only the badge at 100 reads it, so counting stops there, and a maker who has it is never counted again.
  UPDATE maker_count_table m SET plays = x.n FROM (
    SELECT m2.users_id, (SELECT count(*) FROM (SELECT 1 FROM questions_table q JOIN pools_question_table p ON p.questions_id = q.questions_id
        JOIN question_tracker_table t ON t.pools_question_id = p.pools_question_id
        WHERE q.questions_created_by @? format('$.* ? (@ == %s)', to_json(m2.users_id::text))::jsonpath LIMIT 100) l) AS n
      FROM maker_count_table m2 WHERE m2.plays < 100 AND m2.approved > 0) x
   WHERE x.users_id = m.users_id AND x.n <> m.plays;

  UPDATE count_roll_table SET seen = v_seen, rolled_at = now();
  RETURN 'counted';
END $f$;
REVOKE ALL ON FUNCTION public._count_roll(boolean) FROM public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.host_page(p_locale text, p_host_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_03 (5.4j steps 3-4): a host's page and badges, for anyone signed in.
DECLARE v_uid uuid := auth.uid(); v_approved int; v_plays int; v_groups int; v_upheld int; v_followers int;
  v_mine jsonpath := format('$.* ? (@ == %s)', to_json(p_host_id::text))::jsonpath;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Host.sign_up'); END IF;
  IF NOT EXISTS (SELECT 1 FROM users_table WHERE users_id = p_host_id) THEN RETURN jsonb_build_object('status', 'Host.not_found'); END IF;
  -- _public_01: counts kept ready by _count_roll. Nothing here grows with the bank, the players or the followers.
  SELECT approved, plays, followers INTO v_approved, v_plays, v_followers FROM maker_count_table WHERE users_id = p_host_id;
  v_approved := coalesce(v_approved, 0); v_plays := coalesce(v_plays, 0);
  -- A small following is counted as it is now; a large one is the kept number.
  IF coalesce(v_followers, 0) < 5000 THEN SELECT count(*) INTO v_followers FROM users_followers_table WHERE users_creator_id = p_host_id; END IF;
  SELECT count(*) INTO v_groups FROM share_group_table g
  WHERE g.share_group_owner = p_host_id AND g.share_group_closed_at IS NULL
    AND (SELECT count(*) FROM share_group_member_table m WHERE m.share_group_id = g.share_group_id) >= 5;
  SELECT count(*) INTO v_upheld FROM question_correction_table WHERE creator_id = p_host_id;
  RETURN jsonb_build_object(
    'status', 'Host.ok',
    'host', get_user_fields(p_host_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
    'you', p_host_id = v_uid, 'seal', _seal(p_host_id),
    'followers', v_followers,
    'you_follow', EXISTS (SELECT 1 FROM users_followers_table WHERE users_creator_id = p_host_id AND users_id = v_uid),
    'approved_questions', v_approved,
    'plays', v_plays,
    'topics', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('topics_id', x.topics_id, 'topics_identity', (SELECT translation FROM translate(x.topics_identity, p_locale)),
               'topics_image', x.topics_image, 'questions', c.good, 'practice', c.practice) ORDER BY c.n DESC)
        FROM (SELECT t.topics_id, t.topics_identity, t.topics_image FROM topics_table t
               WHERE t.topics_created_by @? v_mine AND t.topics_visible AND t.visibility = 'public'
                 AND coalesce(t.approval_status ->> p_locale, t.approval_status ->> 'en') = 'Approval.approved'
               LIMIT 30) x
        CROSS JOIN LATERAL (SELECT coalesce(k.n, 0) AS n, coalesce(k.good, 0) AS good, coalesce(k.practice, 0) AS practice
          FROM (SELECT 1) one LEFT JOIN topic_count_table k ON k.topics_id = x.topics_id) c), '[]'::jsonb),
    'badges', (SELECT COALESCE(jsonb_agg(b), '[]'::jsonb) FROM (
        SELECT 'Badge.first_question' AS b WHERE v_approved >= 1
        UNION ALL SELECT 'Badge.ten_questions' WHERE v_approved >= 10
        UNION ALL SELECT 'Badge.hundred_plays' WHERE v_plays >= 100
        UNION ALL SELECT 'Badge.group_host' WHERE v_groups >= 1
        UNION ALL SELECT 'Badge.trusted' WHERE v_approved >= 10 AND v_upheld = 0) s));
END;
$function$;

/* ---------- the feed without an account ---------- */
CREATE FUNCTION public.feed_public(p_locale text DEFAULT 'en', p_page int DEFAULT 0) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;

CREATE FUNCTION public._feed_public_card(p_quiz uuid, p_round int, p_day int, p_locale text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH qs AS (SELECT q.*, row_number() OVER (ORDER BY q.share_question_position) - 1 AS at, count(*) OVER () AS n FROM share_question_table q WHERE q.share_quiz_id = p_quiz)
  SELECT _feed_quiz_json(p_quiz, '00000000-0000-0000-0000-000000000000', lower(left(coalesce(p_locale, 'en'), 2))) || jsonb_build_object('why', '[]'::jsonb, 'again', false,
    'question', jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note,
      'percent', CASE WHEN q.feed_answers >= 10 THEN round(100.0 * q.feed_rights / q.feed_answers)::int END,
      'correct', (SELECT o.share_option_id FROM share_option_table o WHERE o.share_question_id = q.share_question_id AND o.share_option_is_correct),
      'options', (SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body) ORDER BY md5(o.share_option_id::text)) FROM share_option_table o WHERE o.share_question_id = q.share_question_id)))
    FROM qs q WHERE q.at = (p_round + p_day) % q.n AND p_round < q.n $f$;

CREATE FUNCTION public.feed_public_quiz(p_code text, p_locale text DEFAULT 'en') RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_quiz uuid;
BEGIN
  SELECT f.share_quiz_id INTO v_quiz FROM share_quiz_table s JOIN feed_quiz_table f USING (share_quiz_id)
   WHERE s.share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND s.share_quiz_status = 'open' AND f.hidden_at IS NULL;
  IF v_quiz IS NULL THEN RETURN '{"status": "Feed.gone"}'; END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'card', _feed_public_card(v_quiz, 0, 0, p_locale),
    'answers', (SELECT jsonb_agg(jsonb_build_object('id', q.share_question_id, 'body', q.share_question_body, 'note', q.share_question_note, 'correct', o.share_option_id, 'words', o.share_option_body) ORDER BY q.share_question_position)
                  FROM share_question_table q JOIN share_option_table o ON o.share_question_id = q.share_question_id AND o.share_option_is_correct WHERE q.share_quiz_id = v_quiz));
END $f$;
REVOKE ALL ON FUNCTION public._feed_public_card(uuid, int, int, text) FROM public, anon, authenticated;
REVOKE ALL ON FUNCTION public.feed_public(text, int), public.feed_public_quiz(text, text) FROM public;
GRANT EXECUTE ON FUNCTION public.feed_public(text, int), public.feed_public_quiz(text, text) TO anon, authenticated, service_role;

SELECT public._count_roll(true);
SELECT cron.schedule('count-roll', '*/10 * * * *', 'SELECT public._count_roll()');
COMMIT;
