-- _quiz_05 TEST (dry run).
BEGIN;

-- ── PIN once per sitting (5.4d, owner 22 Dec 2026) ─────────────────────────────────────────────
-- One number to change: how long a sitting lasts and what it may spend before the PIN is asked again.
CREATE OR REPLACE FUNCTION public._play_grant_rules()
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT '{"minutes": 30, "games": 5, "coins": 5000}'::jsonb $function$;

CREATE TABLE IF NOT EXISTS public.play_grant_table (
  session_id uuid        PRIMARY KEY,
  users_id   uuid        NOT NULL,
  granted_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  games      int         NOT NULL DEFAULT 0,
  spent      numeric     NOT NULL DEFAULT 0
);
ALTER TABLE public.play_grant_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.play_grant_table FROM PUBLIC, anon, authenticated;

-- After a right PIN on this device's session: a new sitting.
CREATE OR REPLACE FUNCTION public.play_grant_issue(p_user uuid, p_session uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  INSERT INTO play_grant_table (session_id, users_id, granted_at, expires_at, games, spent)
  VALUES (p_session, p_user, now(), now() + ((public._play_grant_rules()->>'minutes')::int * INTERVAL '1 minute'), 0, 0)
  ON CONFLICT (session_id) DO UPDATE SET users_id = EXCLUDED.users_id, granted_at = now(), expires_at = EXCLUDED.expires_at, games = 0, spent = 0
$function$;

-- May this join skip the PIN? Same person, same device session, sitting not over, within its games and coins.
CREATE OR REPLACE FUNCTION public.play_grant_check(p_user uuid, p_session uuid, p_challenge uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM play_grant_table g
    WHERE g.session_id = p_session AND g.users_id = p_user AND g.expires_at > now()
      AND g.games < (public._play_grant_rules()->>'games')::int
      AND g.spent + COALESCE((SELECT ct.challenge_price FROM challenge_table ct WHERE ct.challenge_id = p_challenge), 0)
          <= (public._play_grant_rules()->>'coins')::numeric)
$function$;

-- A game joined in this sitting (after the join succeeded).
CREATE OR REPLACE FUNCTION public.play_grant_record(p_user uuid, p_session uuid, p_challenge uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  UPDATE play_grant_table
  SET games = games + 1, spent = spent + COALESCE((SELECT ct.challenge_price FROM challenge_table ct WHERE ct.challenge_id = p_challenge), 0)
  WHERE session_id = p_session AND users_id = p_user
$function$;

-- ── The device each seat joined from (5.4f measure 7) ────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.seat_device_table (
  pools_id    uuid        NOT NULL,
  users_id    uuid        NOT NULL,
  session_id  uuid,
  ip          text,
  user_agent  text,
  device_name text,
  platform    text,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (pools_id, users_id)
);
ALTER TABLE public.seat_device_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.seat_device_table FROM PUBLIC, anon, authenticated;

-- Records the joining device (IP and user agent from the sign-in session, name and platform from the
-- app); true when another seat in the game came from the same device.
CREATE OR REPLACE FUNCTION public.seat_record(p_user uuid, p_pool uuid, p_session uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'extensions'
AS $function$
BEGIN
  INSERT INTO public.seat_device_table (pools_id, users_id, session_id, ip, user_agent, device_name, platform)
  SELECT p_pool, p_user, p_session, host(s.ip)::text, s.user_agent, d.device_name, d.platform
  FROM (SELECT 1) one
  LEFT JOIN auth.sessions s ON s.id = p_session
  LEFT JOIN public.session_devices d ON d.session_id = p_session
  ON CONFLICT (pools_id, users_id) DO NOTHING;
  RETURN public._seat_shared(p_pool, p_user);
END;
$function$;

-- Another seat in the game from the same device: the same IP and browser or app, and the same device
-- name when both are known. Evidence only (a household can share a connection).
CREATE OR REPLACE FUNCTION public._seat_shared(p_pool uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM seat_device_table me
    JOIN seat_device_table other ON other.pools_id = me.pools_id AND other.users_id <> me.users_id
    WHERE me.pools_id = p_pool AND me.users_id = p_user
      AND me.ip IS NOT NULL AND me.ip = other.ip
      AND me.user_agent IS NOT NULL AND me.user_agent = other.user_agent
      AND (me.device_name IS NULL OR other.device_name IS NULL OR me.device_name = other.device_name))
$function$;

-- ── Repeated pairings (5.4f measure 7) ────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.pairing_flag_table (
  user_a     uuid        NOT NULL,
  user_b     uuid        NOT NULL,
  window_end date        NOT NULL,
  games      int         NOT NULL,
  a_wins     int         NOT NULL,
  b_wins     int         NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_a, user_b, window_end)
);
ALTER TABLE public.pairing_flag_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pairing_flag_table FROM PUBLIC, anon, authenticated;

-- Nightly: two accounts that met in finished 1v1 games 3+ times in the last 7 days, one winning at least 80 per cent of them.
CREATE OR REPLACE FUNCTION public.pairing_scan()
 RETURNS int
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE n int;
BEGIN
  WITH duels AS (
    SELECT p.pools_id,
           min(m.users_id::text)::uuid AS a, max(m.users_id::text)::uuid AS b,
           (array_agg(m.users_id ORDER BY m.pools_members_rank))[1] AS winner
    FROM pools_table p
    JOIN challenge_table ct ON ct.challenge_id = p.challenge_id
    JOIN game_mode_table gm ON gm.game_mode_id = ct.game_mode_id AND gm.game_mode_checker = 'GameMode.1v1'
    JOIN pools_members_table m ON m.pools_id = p.pools_id
    WHERE p.pools_completed_at IS NOT NULL AND p.pools_completed_at::timestamptz > now() - INTERVAL '7 days'
    GROUP BY p.pools_id HAVING count(*) = 2
  ), pairs AS (
    SELECT a, b, count(*) AS games, count(*) FILTER (WHERE winner = a) AS a_wins, count(*) FILTER (WHERE winner = b) AS b_wins
    FROM duels GROUP BY a, b
  )
  INSERT INTO pairing_flag_table (user_a, user_b, window_end, games, a_wins, b_wins)
  SELECT a, b, CURRENT_DATE, games, a_wins, b_wins FROM pairs
  WHERE games >= 3 AND GREATEST(a_wins, b_wins) >= 0.8 * games
  ON CONFLICT (user_a, user_b, window_end) DO UPDATE SET games = EXCLUDED.games, a_wins = EXCLUDED.a_wins, b_wins = EXCLUDED.b_wins;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END;
$function$;

REVOKE ALL ON FUNCTION public.play_grant_issue(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.play_grant_check(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.play_grant_record(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.seat_record(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._seat_shared(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.pairing_scan() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.play_grant_issue(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.play_grant_check(uuid, uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.play_grant_record(uuid, uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.seat_record(uuid, uuid, uuid) TO service_role;

CREATE OR REPLACE FUNCTION public._integrity_score(p_pool uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  WITH sig AS (
    SELECT t.question_tracker_signals AS s, t.question_tracker_question_status AS st, t.question_tracker_time_taken AS tt
    FROM question_tracker_table t
    JOIN pools_question_table pqt ON pqt.pools_question_id = t.pools_question_id
    WHERE pqt.pools_id = p_pool AND t.users_id = p_user
  ), per_q AS (
    SELECT
      (CASE WHEN jsonb_typeof(s->'left_app') = 'number' THEN (s->>'left_app')::numeric ELSE 0 END) > 0 AS left_app,
      ((CASE WHEN jsonb_typeof(s->'copy') = 'number' THEN (s->>'copy')::numeric ELSE 0 END)
        + (CASE WHEN jsonb_typeof(s->'paste') = 'number' THEN (s->>'paste')::numeric ELSE 0 END)) > 0 AS copy_paste,
      (CASE WHEN jsonb_typeof(s->'blur') = 'number' THEN (s->>'blur')::numeric ELSE 0 END) > 0 AS blur,
      (st = 'Question.completed' AND tt < 0.8) AS fast
    FROM sig
  ), pen AS (
    SELECT left_app, copy_paste, blur, fast,
           (CASE WHEN left_app THEN 15 ELSE 0 END) + (CASE WHEN copy_paste THEN 20 ELSE 0 END)
         + (CASE WHEN fast THEN 10 ELSE 0 END) + (CASE WHEN blur THEN 5 ELSE 0 END) AS p
    FROM per_q
  )
  SELECT jsonb_build_object(
    -- _quiz_05: another seat in this game joined from the same device: -40, and it counts as one
    -- flagged item (so it holds a prize together with one other flagged question, never alone).
    'score', GREATEST(0, 100 - COALESCE(SUM(p), 0) - CASE WHEN public._seat_shared(p_pool, p_user) THEN 40 ELSE 0 END)::int,
    'questions', COUNT(*),
    'questions_flagged', COUNT(*) FILTER (WHERE p > 0) + CASE WHEN public._seat_shared(p_pool, p_user) THEN 1 ELSE 0 END,
    'shared_device', public._seat_shared(p_pool, p_user),
    'left_app', COUNT(*) FILTER (WHERE left_app),
    'copy_paste', COUNT(*) FILTER (WHERE copy_paste),
    'fast', COUNT(*) FILTER (WHERE fast),
    'blur', COUNT(*) FILTER (WHERE blur))
  FROM pen
$function$;

CREATE OR REPLACE FUNCTION public.integrity_holds(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN
    RETURN jsonb_build_object('status', 'Hold.not_allowed');
  END IF;
  RETURN jsonb_build_object('status', 'Hold.list', 'holds', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'prize_hold_id', h.prize_hold_id, 'pools_id', h.pools_id, 'amount', h.amount, 'score', h.score, 'evidence', h.evidence,
      'void_votes', cardinality(h.void_votes), 'you_voted', auth.uid() = ANY (h.void_votes),
      'created_at', h.created_at, 'release_at', h.created_at + INTERVAL '72 hours',
      'topic', (SELECT translation FROM translate(t.topics_identity, p_locale)),
      'player', get_user_fields(h.users_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])
    ) ORDER BY h.created_at)
    FROM prize_hold_table h
    JOIN pools_table p ON p.pools_id = h.pools_id
    LEFT JOIN topics_table t ON t.topics_id = p.topics_id
    WHERE h.hold_status = 'held'), '[]'::jsonb),
    -- _quiz_05: accounts that keep meeting in 1v1 with lopsided results (the nightly scan, last 14 days).
    'pairings', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'games', pf.games, 'a_wins', pf.a_wins, 'b_wins', pf.b_wins, 'found_on', pf.window_end,
        'a', get_user_fields(pf.user_a, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
        'b', get_user_fields(pf.user_b, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])
      ) ORDER BY pf.window_end DESC, pf.games DESC)
      FROM pairing_flag_table pf WHERE pf.window_end > CURRENT_DATE - 14), '[]'::jsonb));
END;
$function$;

DO $test$
DECLARE v_a uuid; v_b uuid; v_ch uuid; v_cheap uuid; v_topic uuid; v_pool uuid; v_sa uuid := gen_random_uuid(); v_sb uuid := gen_random_uuid();
        v_shared boolean; v_score jsonb; ok1 boolean; ok2 boolean; ok3 boolean; ok4 boolean; ok5 boolean; n int;
BEGIN
  SELECT u INTO v_a FROM (SELECT DISTINCT users_id AS u FROM pools_members_table ORDER BY 1 LIMIT 1) s;
  SELECT u INTO v_b FROM (SELECT DISTINCT users_id AS u FROM pools_members_table ORDER BY 1 LIMIT 1 OFFSET 1) s;
  SELECT challenge_id INTO v_ch FROM challenge_table WHERE challenge_price > 0 ORDER BY challenge_price DESC LIMIT 1;
  SELECT challenge_id INTO v_cheap FROM challenge_table WHERE challenge_price > 0 ORDER BY challenge_price LIMIT 1;

  -- The sitting: no grant, then a grant, then the same person on another device, then the cap.
  ok1 := play_grant_check(v_a, v_sa, v_cheap);
  PERFORM play_grant_issue(v_a, v_sa);
  ok2 := play_grant_check(v_a, v_sa, v_cheap);
  ok3 := play_grant_check(v_a, v_sb, v_cheap);
  ok4 := play_grant_check(v_b, v_sa, v_cheap);
  FOR i IN 1..5 LOOP PERFORM play_grant_record(v_a, v_sa, v_cheap); END LOOP;
  ok5 := play_grant_check(v_a, v_sa, v_cheap);
  IF ok1 OR NOT ok2 OR ok3 OR ok4 OR ok5 THEN RAISE EXCEPTION 'TEST: grants % % % % %', ok1, ok2, ok3, ok4, ok5; END IF;
  UPDATE play_grant_table SET expires_at = now() - INTERVAL '1 minute', games = 0, spent = 0 WHERE session_id = v_sa;
  IF play_grant_check(v_a, v_sa, v_cheap) THEN RAISE EXCEPTION 'TEST: an expired sitting skipped the PIN'; END IF;

  -- Two seats from one device in a game: evidence in the score.
  SELECT qt.topics_id INTO v_topic FROM questions_table qt LIMIT 1;
  INSERT INTO pools_table (topics_id, challenge_id, pools_locale) VALUES (v_topic, v_ch, 'en') RETURNING pools_id INTO v_pool;
  INSERT INTO seat_device_table (pools_id, users_id, session_id, ip, user_agent, device_name, platform) VALUES
    (v_pool, v_a, v_sa, '102.89.1.5', 'Dart/3.5 (dart:io)', 'Infinix X6711', 'android');
  v_shared := seat_record(v_b, v_pool, v_sb);  -- no auth session for v_sb: nothing to compare yet
  IF v_shared THEN RAISE EXCEPTION 'TEST: an unknown device counted as shared'; END IF;
  UPDATE seat_device_table SET ip = '102.89.1.5', user_agent = 'Dart/3.5 (dart:io)', device_name = 'Infinix X6711' WHERE pools_id = v_pool AND users_id = v_b;
  IF NOT _seat_shared(v_pool, v_b) THEN RAISE EXCEPTION 'TEST: the same device not seen'; END IF;
  UPDATE seat_device_table SET device_name = 'Tecno Spark 10' WHERE pools_id = v_pool AND users_id = v_b;
  IF _seat_shared(v_pool, v_b) THEN RAISE EXCEPTION 'TEST: two phones on one Wi-Fi counted as one device'; END IF;
  UPDATE seat_device_table SET device_name = 'Infinix X6711' WHERE pools_id = v_pool AND users_id = v_b;
  v_score := _integrity_score(v_pool, v_b);
  IF (v_score->>'score')::int <> 60 OR (v_score->>'questions_flagged')::int <> 1 OR (v_score->>'shared_device')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'TEST: score %', v_score;
  END IF;

  n := pairing_scan();
  RAISE EXCEPTION 'DRYRUN_OK grants=ok shared_score=% flagged=% pairs_flagged=%', v_score->>'score', v_score->>'questions_flagged', n;
END
$test$;
ROLLBACK;
