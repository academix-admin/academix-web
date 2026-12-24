BEGIN;
CREATE OR REPLACE FUNCTION public.update_pool_status(p_pools_id uuid, p_previous_task text DEFAULT NULL::text, p_public boolean DEFAULT true)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    pool_record      JSONB;
    challenge_record JSONB;
    members_count    INT;
    config           JSONB;
    api_url          TEXT;
    bearer_token     TEXT;
    duration         INT := 0;
    difference       INT := 0;
    req_id           TEXT;
    task             TEXT;
    jobEndTime       TIMESTAMP WITH TIME ZONE;
    executionTime    TIMESTAMP WITH TIME ZONE;
    schedule_time    TIMESTAMP WITH TIME ZONE;
BEGIN
    config       := get_platform_config();
    bearer_token := config->>'scheduler_bearer_token';
    api_url      := config->>'scheduler_api_url';

    -- FOR UPDATE on the initial fetch serializes concurrent scheduler firings
    -- for the same pool. Without this, two simultaneous invocations both read
    -- the same pools_job, both pass the guard check below, and both proceed —
    -- causing double transitions (e.g. two start_pools_quiz calls).
    SELECT row_to_json(pt) INTO pool_record
    FROM pools_table pt
    WHERE pt.pools_id = p_pools_id
    FOR UPDATE;

    IF pool_record IS NULL
      OR (
        (pool_record->>'pools_job')::TEXT <> p_previous_task
        AND p_previous_task IS NOT NULL
      )
    THEN
        RETURN;
    END IF;

    SELECT row_to_json(ct) INTO challenge_record
    FROM challenge_table ct
    WHERE ct.challenge_id = (pool_record->>'challenge_id')::UUID;

    IF challenge_record IS NULL THEN
        RETURN;
    END IF;

    SELECT COUNT(pmt.users_id) INTO members_count
    FROM pools_members_table pmt
    WHERE pmt.pools_id = (pool_record->>'pools_id')::UUID;

    -- ── Determine next task ───────────────────────────────────────────────────
    IF p_previous_task IS NULL THEN

        IF p_public = TRUE THEN
            task     := 'PoolJob.waiting';
            duration := (challenge_record->>'challenge_waiting_time')::INT;
            -- _games_01: a scheduled game (a start time in the future) waits until its start time.
            schedule_time := (pool_record->>'pools_starting_at')::TIMESTAMPTZ;
            IF schedule_time IS NOT NULL AND schedule_time > NOW() + INTERVAL '5 seconds' THEN
                duration := CEIL(EXTRACT(EPOCH FROM (schedule_time - NOW())))::INT;
            END IF;
        ELSE
            schedule_time := (pool_record->>'pools_starting_at')::TIMESTAMPTZ;
            IF schedule_time IS NOT NULL AND schedule_time > NOW() THEN
                task     := 'PoolJob.schedule';
                duration := EXTRACT(EPOCH FROM (schedule_time - NOW()));
            END IF;
        END IF;

    ELSIF p_previous_task = 'PoolJob.waiting' THEN

        IF (pool_record->>'pools_status')::TEXT = 'Pools.sealed'
          OR members_count >= (challenge_record->>'challenge_min_participants')::INT
        THEN
            -- _quiz_01: start_pools_quiz returns 0 when it could not start the quiz (no fair question
            -- set, or the entry charge failed). It went on to "starting" and "in play" anyway, with
            -- the pool still open: players saw it in play and could never play. Return every entry.
            IF COALESCE(start_pools_quiz((pool_record->>'pools_id')::UUID), 0) <= 0 THEN
                PERFORM cancel_pool_quiz((pool_record->>'pools_id')::UUID);  -- _quiz_02
                RETURN;
            END IF;
            task     := 'PoolJob.start_pool';
            duration := (challenge_record->>'challenge_starting_time')::INT;
        ELSE
            -- _quiz_02: not enough players. Cancelled, entries returned, players told.
            PERFORM cancel_pool_quiz((pool_record->>'pools_id')::UUID);
            RETURN;
        END IF;

    ELSIF p_previous_task = 'PoolJob.start_pool' THEN

        task       := 'PoolJob.pool_period';
        difference := GREATEST(0, EXTRACT(EPOCH FROM (
            NOW() - (pool_record->>'pools_job_end_at')::TIMESTAMPTZ
        )));

        SELECT pt.pools_duration INTO duration
        FROM pools_table pt
        WHERE pt.pools_id = (pool_record->>'pools_id')::UUID;

        duration := (challenge_record->>'challenge_overhead_time')::INT
                  + duration
                  - difference;

    ELSIF p_previous_task = 'PoolJob.pool_period' THEN

        PERFORM record_pool((pool_record->>'pools_id')::UUID);
        RETURN;

    END IF;

    IF duration IS NULL OR duration <= 0 THEN
        PERFORM cancel_pool_quiz((pool_record->>'pools_id')::UUID);  -- _quiz_02
        RETURN;
    END IF;

    jobEndTime    := clock_timestamp() + (duration * INTERVAL '1 second');
    executionTime := jobEndTime;

    UPDATE pools_table
    SET pools_job        = task,
        pools_job_end_at = jobEndTime
    WHERE pools_id = p_pools_id;

    SELECT net.http_post(
        url     := api_url,
        headers := jsonb_build_object(
            'Authorization', bearer_token,
            'Content-Type',  'application/json'
        ),
        body    := jsonb_build_object(
            'record', jsonb_build_object(
                'pools_id',          (pool_record->>'pools_id')::UUID,
                'utc_execution_time', executionTime,
                'task',              task
            )
        )
    ) INTO req_id;

    RAISE NOTICE 'HTTP request sent with req_id: %', req_id;

EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'update_pool_status error for pool %: %', p_pools_id, SQLERRM;
END;
$function$;

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('scheduled_games', 'off', 'The daily scheduled game (_games_01, owner 24 Dec 2026): on or off. Off until launch.'),
  ('scheduled_game_time', '20:00', 'Start time of the daily game, Africa/Lagos.'),
  ('scheduled_game_challenge', 'MINI', 'Challenge of the daily game (its English name).')
ON CONFLICT (config_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.scheduled_game_table (
  game_date date PRIMARY KEY,
  pools_id uuid,
  topics_id uuid NOT NULL,
  challenge_id uuid NOT NULL,
  starts_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.scheduled_game_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scheduled_game_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.schedule_daily_game(p_date date DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'extensions', 'personal' AS $f$
DECLARE
  v_date date := coalesce(p_date, (now() AT TIME ZONE 'Africa/Lagos')::date);
  v_cfg jsonb := (SELECT jsonb_object_agg(config_key, config_value) FROM platform_config_table);
  v_challenge uuid; v_count int; v_start timestamptz; v_topics uuid[]; v_topic uuid; v_pool uuid; i int; n int;
BEGIN
  IF lower(coalesce(v_cfg->>'scheduled_games', 'off')) <> 'on' THEN RETURN jsonb_build_object('status', 'Games.off'); END IF;
  IF EXISTS (SELECT 1 FROM scheduled_game_table WHERE game_date = v_date) THEN RETURN jsonb_build_object('status', 'Games.exists'); END IF;
  SELECT challenge_id, challenge_question_count INTO v_challenge, v_count FROM challenge_table
   WHERE challenge_identity->>'en' = coalesce(v_cfg->>'scheduled_game_challenge', 'MINI') AND challenge_visible;
  IF v_challenge IS NULL THEN RETURN jsonb_build_object('status', 'Games.no_challenge'); END IF;
  v_start := (v_date + coalesce(v_cfg->>'scheduled_game_time', '20:00')::time) AT TIME ZONE 'Africa/Lagos';
  IF v_start <= now() + INTERVAL '10 minutes' THEN RETURN jsonb_build_object('status', 'Games.too_late'); END IF;

  -- Topics with enough approved, visible questions: the launch bank's first (in its order), then the rest by name.
  SELECT array_agg(tid ORDER BY bank_order NULLS LAST, name) INTO v_topics FROM (
    SELECT tt.topics_id AS tid, tt.topics_identity->>'en' AS name,
           (SELECT row_number FROM (SELECT bank_topic_published_topic_id p, row_number() OVER (ORDER BY bank_topic_group, bank_topic_name) FROM question_bank_topic_table) b WHERE b.p = tt.topics_id) AS bank_order
      FROM topics_table tt
     WHERE tt.topics_visible AND tt.visibility = 'public' AND tt.approval_status->>'en' = 'Approval.approved'
       AND (SELECT count(*) FROM questions_table q WHERE q.topics_id = tt.topics_id AND q.questions_visible
              AND q.approval_status->>'en' = 'Approval.approved' AND q.questions_bank = 'paid') >= v_count * 3) s;
  n := coalesce(array_length(v_topics, 1), 0);
  IF n = 0 THEN RETURN jsonb_build_object('status', 'Games.no_topic'); END IF;

  -- A different topic each day; skip one that already has an open pool for this challenge.
  FOR i IN 0..n - 1 LOOP
    v_topic := v_topics[1 + ((v_date - DATE '2026-01-01') + i) % n];
    EXIT WHEN NOT EXISTS (SELECT 1 FROM pools_table WHERE topics_id = v_topic AND challenge_id = v_challenge AND pools_locale = 'en' AND pools_status = 'Pools.open');
    v_topic := NULL;
  END LOOP;
  IF v_topic IS NULL THEN RETURN jsonb_build_object('status', 'Games.no_free_topic'); END IF;

  -- The pool, starting at 20:00: the insert trigger asks update_pool_status, which waits until then.
  INSERT INTO pools_table (topics_id, challenge_id, pools_locale, pools_starting_at)
  VALUES (v_topic, v_challenge, 'en', v_start) RETURNING pools_id INTO v_pool;
  INSERT INTO scheduled_game_table (game_date, pools_id, topics_id, challenge_id, starts_at) VALUES (v_date, v_pool, v_topic, v_challenge, v_start);
  RETURN jsonb_build_object('status', 'Games.ok', 'pools_id', v_pool, 'topics_id', v_topic, 'starts_at', v_start);
END $f$;
REVOKE ALL ON FUNCTION public.schedule_daily_game(date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.schedule_daily_game(date) TO service_role;

-- For the apps: today's game (or the next one), and whether the caller has joined.
CREATE OR REPLACE FUNCTION public.get_scheduled_game(p_locale text DEFAULT 'en')
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'extensions', 'personal' AS $f$
DECLARE g record;
BEGIN
  SELECT sg.*, p.pools_status, p.pools_job, c.challenge_price, c.challenge_min_participants, c.challenge_question_count, t.topics_identity
    INTO g FROM scheduled_game_table sg
    LEFT JOIN pools_table p ON p.pools_id = sg.pools_id
    JOIN challenge_table c ON c.challenge_id = sg.challenge_id
    JOIN topics_table t ON t.topics_id = sg.topics_id
   WHERE sg.starts_at > now() - INTERVAL '30 minutes'
   ORDER BY sg.starts_at LIMIT 1;
  IF g IS NULL THEN RETURN jsonb_build_object('status', 'Games.none'); END IF;
  RETURN jsonb_build_object('status', 'Games.ok',
    'starts_at', g.starts_at, 'topics_id', g.topics_id, 'challenge_id', g.challenge_id, 'pools_id', g.pools_id,
    'topic', coalesce(g.topics_identity->>p_locale, g.topics_identity->>'default', g.topics_identity->>'en'),
    'price', g.challenge_price, 'min_players', g.challenge_min_participants, 'questions', g.challenge_question_count,
    'pool_status', g.pools_status, 'started', g.pools_job IS DISTINCT FROM 'PoolJob.waiting',
    'players', (SELECT count(*) FROM pools_members_table m WHERE m.pools_id = g.pools_id),
    'joined', EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = g.pools_id AND m.users_id = auth.uid()));
END $f$;
REVOKE ALL ON FUNCTION public.get_scheduled_game(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_scheduled_game(text) TO authenticated, service_role;

SELECT cron.schedule('scheduled-daily-game', '0 6 * * *', 'SELECT public.schedule_daily_game()');

DO $t$ DECLARE r jsonb; v_pool uuid; v_end timestamptz; v_start timestamptz; v_tomorrow date := (now() AT TIME ZONE 'Africa/Lagos')::date + 1; v_user uuid; v_topic2 uuid; v_wait int;
BEGIN
  IF schedule_daily_game(v_tomorrow)->>'status' <> 'Games.off' THEN RAISE EXCEPTION 'TEST ran while switched off'; END IF;
  UPDATE platform_config_table SET config_value = 'on' WHERE config_key = 'scheduled_games';
  -- a launch-bank topic with 30 approved questions, published the way launch will do it
  DECLARE v_bt uuid; v_admin uuid; k int;
  BEGIN
    SELECT users_id INTO v_admin FROM users_table WHERE public._is_examiner(users_id) LIMIT 1;
    INSERT INTO question_bank_topic_table (bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('AAA Daily game test', 'general', 'adults', 'approved') RETURNING bank_topic_id INTO v_bt;
    FOR k IN 1..30 LOOP
      INSERT INTO question_bank_draft_table (bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_passed)
      VALUES (v_bt, 'Daily game test question ' || k || '?', '[{"text":"Right","correct":true},{"text":"W1","correct":false},{"text":"W2","correct":false},{"text":"W3","correct":false}]', true);
    END LOOP;
    PERFORM bank_publish(v_admin, v_bt);
  END;
  r := schedule_daily_game(v_tomorrow);
  IF r->>'status' <> 'Games.ok' THEN RAISE EXCEPTION 'TEST not scheduled: %', r; END IF;
  v_pool := (r->>'pools_id')::uuid; v_start := (r->>'starts_at')::timestamptz;
  IF to_char(v_start AT TIME ZONE 'Africa/Lagos', 'HH24:MI') <> '20:00' THEN RAISE EXCEPTION 'TEST not 8pm Lagos: %', v_start; END IF;
  SELECT pools_job_end_at INTO v_end FROM pools_table WHERE pools_id = v_pool AND pools_job = 'PoolJob.waiting' AND pools_status = 'Pools.open';
  IF v_end IS NULL OR abs(EXTRACT(EPOCH FROM (v_end - v_start))) > 5 THEN RAISE EXCEPTION 'TEST the pool does not wait until 8pm: % vs %', v_end, v_start; END IF;
  IF schedule_daily_game(v_tomorrow)->>'status' <> 'Games.exists' THEN RAISE EXCEPTION 'TEST scheduled twice'; END IF;
  SELECT users_id INTO v_user FROM users_table LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
  r := get_scheduled_game('en');
  IF r->>'status' <> 'Games.ok' OR (r->>'pools_id')::uuid <> v_pool OR r->>'topic' IS NULL OR (r->>'joined')::boolean OR (r->>'started')::boolean THEN RAISE EXCEPTION 'TEST get_scheduled_game: %', r; END IF;
  -- a normal pool still waits the challenge's waiting time
  SELECT topics_id INTO v_topic2 FROM topics_table WHERE topics_id <> (r->>'topics_id')::uuid LIMIT 1;
  INSERT INTO pools_table (topics_id, challenge_id, pools_locale) VALUES (v_topic2, '7832bc4f-7b50-46e5-9ec3-ef5684232e90', 'fr') RETURNING pools_id INTO v_pool;
  SELECT EXTRACT(EPOCH FROM (pools_job_end_at::timestamptz - now()))::int INTO v_wait FROM pools_table WHERE pools_id = v_pool;
  IF v_wait NOT BETWEEN 55 AND 65 THEN RAISE EXCEPTION 'TEST a normal pool waits % s (expected 60)', v_wait; END IF;
  RAISE EXCEPTION 'DRYRUN_OK off by default; 8pm Lagos pool waits until its start; once a day; app read; normal pools unchanged (topic %)', r->>'topic';
END $t$;
ROLLBACK;
