-- _quiz_03b TEST (dry run).
BEGIN;
CREATE OR REPLACE FUNCTION public.quiz_next_question(p_locale text, p_pool_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_03 (APM: question first, per-player order, server timing). The next question for the
-- caller, without its options: a question served and not yet answered comes back (the app was
-- reopened), otherwise the next one in this player's own order (same questions for everyone in the
-- pool, so the match stays fair). Records when it was served; the options come from
-- quiz_reveal_options after `reveal_in_ms`. Members only, only while play is open.
DECLARE
    v_user UUID; v_country TEXT; v_gender TEXT; v_age TEXT;
    v_pool RECORD;
    v_next RECORD;
    v_total INT;
    v_done INT;
    v_delay INT;
    v_serve RECORD;
BEGIN
    SELECT g.users_id, g.country, g.gender, g.age INTO v_user, v_country, v_gender, v_age FROM public.gate_check(NULL, p_locale) g;
    IF v_user IS NULL THEN
        RETURN jsonb_build_object('status', 'Pool.not_allowed');
    END IF;

    SELECT * INTO v_pool FROM pools_table WHERE pools_id = p_pool_id;
    IF NOT FOUND
      OR v_pool.pools_status <> 'Pools.active'
      OR v_pool.pools_allow_submission IS NOT TRUE
      OR NOT (
          (v_pool.pools_job = 'PoolJob.start_pool' AND NOW() >= v_pool.pools_job_end_at::timestamptz)
          OR (v_pool.pools_job = 'PoolJob.pool_period' AND NOW() < v_pool.pools_job_end_at::timestamptz)
      )
      OR NOT EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = v_pool.pools_id AND m.users_id = v_user)
    THEN
        RETURN jsonb_build_object('status', 'Pool.not_allowed');
    END IF;

    -- _quiz_03b: a question served to this player whose time is over (from the options shown, or from
    -- when they were due if never asked for) and that has no answer is a miss: recorded as failed at
    -- the full time, so the next question can come. The phone has nothing valid to send when time runs
    -- out with nothing chosen.
    INSERT INTO question_tracker_table (users_id, pools_question_id, question_tracker_time_taken, question_tracker_question_status)
    SELECT v_user, s.pools_question_id, COALESCE(qtit.question_time_value, 0), 'Question.failed'
    FROM pools_question_serve_table s
    JOIN pools_question_table pqt ON pqt.pools_question_id = s.pools_question_id
    JOIN questions_table qt ON qt.questions_id = pqt.questions_id
    LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
    WHERE s.users_id = v_user AND pqt.pools_id = p_pool_id
      AND NOT EXISTS (SELECT 1 FROM question_tracker_table t WHERE t.pools_question_id = s.pools_question_id AND t.users_id = v_user)
      AND clock_timestamp() > COALESCE(s.revealed_at, s.served_at + make_interval(secs => s.reveal_after_ms / 1000.0))
                              + make_interval(secs => COALESCE(qtit.question_time_value, 0) + 3)
    ON CONFLICT (pools_question_id, users_id) DO NOTHING;

    SELECT count(*) INTO v_total FROM pools_question_table WHERE pools_id = p_pool_id;
    SELECT count(*) INTO v_done
    FROM question_tracker_table qtt
    JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
    WHERE pqt.pools_id = p_pool_id AND qtt.users_id = v_user;

    SELECT pqt.pools_question_id, pqt.questions_id INTO v_next
    FROM pools_question_table pqt
    LEFT JOIN pools_question_serve_table s ON s.pools_question_id = pqt.pools_question_id AND s.users_id = v_user
    WHERE pqt.pools_id = p_pool_id
      AND NOT EXISTS (SELECT 1 FROM question_tracker_table t
                      WHERE t.pools_question_id = pqt.pools_question_id AND t.users_id = v_user)
    ORDER BY (s.served_at IS NULL), md5(p_pool_id::text || v_user::text || pqt.pools_question_id::text)
    LIMIT 1;

    IF v_next.pools_question_id IS NULL THEN
        RETURN jsonb_build_object('status', 'Quiz.done', 'answered', v_done, 'total', v_total);
    END IF;

    -- Reading time before the options: about 35 ms a character, between 1.2 s and 3 s.
    SELECT GREATEST(1200, LEAST(3000, length(COALESCE((SELECT translation FROM translate(qt.questions_identity, p_locale)), '')) * 35))
    INTO v_delay
    FROM questions_table qt WHERE qt.questions_id = v_next.questions_id;

    INSERT INTO pools_question_serve_table (pools_question_id, users_id, reveal_after_ms)
    VALUES (v_next.pools_question_id, v_user, COALESCE(v_delay, 1500))
    ON CONFLICT (pools_question_id, users_id) DO NOTHING;

    SELECT served_at, reveal_after_ms, revealed_at INTO v_serve
    FROM pools_question_serve_table
    WHERE pools_question_id = v_next.pools_question_id AND users_id = v_user;

    RETURN (
        SELECT jsonb_build_object(
            'status', 'Question.served',
            'answered', v_done,
            'total', v_total,
            'position', v_done + 1,
            'reveal_in_ms', GREATEST(0, v_serve.reveal_after_ms - (EXTRACT(EPOCH FROM (clock_timestamp() - v_serve.served_at)) * 1000)::INT),
            'revealed', v_serve.revealed_at IS NOT NULL,
            'question', jsonb_build_object(
                'pools_question_id', v_next.pools_question_id,
                'question_data', jsonb_build_object(
                    'questions_id', qt.questions_id,
                    'questions_image', qt.questions_image,
                    'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale))
                ),
                'options_data', NULL,
                'question_time_data', jsonb_build_object(
                    'question_time_id', qtit.question_time_id,
                    'question_time_value', qtit.question_time_value
                ),
                'question_type_data', jsonb_build_object(
                    'question_type_id', qtt.question_type_id,
                    'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity, p_locale)),
                    'question_type_local_identity', qtt.question_type_local_identity
                )
            )
        )
        FROM questions_table qt
        LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
        LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
        WHERE qt.questions_id = v_next.questions_id
    );
END;
$function$;
DO $test$
DECLARE v_user UUID; v_topic UUID; v_ch UUID; v_pool UUID; r JSONB; v_first UUID; v_status TEXT;
BEGIN
  SELECT m.users_id INTO v_user FROM pools_members_table m ORDER BY m.pools_members_created_at DESC LIMIT 1;
  SELECT ct.challenge_id INTO v_ch FROM challenge_table ct LIMIT 1;
  SELECT qt.topics_id INTO v_topic FROM questions_table qt WHERE EXISTS (SELECT 1 FROM options_table o WHERE o.questions_id = qt.questions_id)
  GROUP BY qt.topics_id HAVING count(*) >= 3 LIMIT 1;
  INSERT INTO pools_table (topics_id, challenge_id, pools_locale, pools_visible) VALUES (v_topic, v_ch, 'en', TRUE) RETURNING pools_id INTO v_pool;
  INSERT INTO pools_members_table (pools_id, users_id) VALUES (v_pool, v_user);
  INSERT INTO pools_question_table (pools_id, questions_id, users_id)
  SELECT v_pool, qt.questions_id, v_user FROM questions_table qt WHERE qt.topics_id = v_topic
    AND EXISTS (SELECT 1 FROM options_table o WHERE o.questions_id = qt.questions_id) LIMIT 3;
  UPDATE pools_table SET pools_status = 'Pools.active', pools_job = 'PoolJob.pool_period', pools_allow_submission = TRUE,
         pools_starting_at = NOW()::text, pools_job_end_at = (NOW() + INTERVAL '10 minutes')::text WHERE pools_id = v_pool;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
  r := quiz_next_question('en', v_pool);
  v_first := (r->'question'->>'pools_question_id')::uuid;
  -- Its time ran out long ago, unanswered.
  UPDATE pools_question_serve_table SET served_at = clock_timestamp() - INTERVAL '10 minutes', revealed_at = clock_timestamp() - INTERVAL '10 minutes'
  WHERE pools_question_id = v_first AND users_id = v_user;
  r := quiz_next_question('en', v_pool);
  SELECT question_tracker_question_status INTO v_status FROM question_tracker_table WHERE pools_question_id = v_first AND users_id = v_user;
  IF v_status IS DISTINCT FROM 'Question.failed' THEN RAISE EXCEPTION 'TEST: the timed-out question was not a miss: %', v_status; END IF;
  IF (r->'question'->>'pools_question_id')::uuid = v_first OR r->>'position' <> '2' THEN RAISE EXCEPTION 'TEST: play did not move on: %', r; END IF;
  RAISE EXCEPTION 'DRYRUN_OK missed=% next_position=%', v_status, r->>'position';
END
$test$;
ROLLBACK;
