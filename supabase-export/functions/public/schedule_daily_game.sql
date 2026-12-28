-- schema:   public
-- function: schedule_daily_game(p_date date)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.schedule_daily_game(p_date date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  v_date date := coalesce(p_date, (now() AT TIME ZONE 'Africa/Lagos')::date);
  v_cfg jsonb := (SELECT jsonb_object_agg(config_key, config_value) FROM platform_config_table);
  v_challenge uuid; v_count int; v_start timestamptz; v_topics uuid[]; v_topic uuid; v_pool uuid; i int; n int;
BEGIN
  IF lower(coalesce(v_cfg->>'scheduled_games', 'off')) <> 'on' THEN RETURN jsonb_build_object('status', 'Games.off'); END IF;
  IF EXISTS (SELECT 1 FROM scheduled_game_table WHERE game_date = v_date) THEN RETURN jsonb_build_object('status', 'Games.exists'); END IF;
  SELECT challenge_id, challenge_question_count INTO v_challenge, v_count FROM challenge_table
   WHERE users_id IS NULL AND challenge_key = coalesce(v_cfg->>'scheduled_game_challenge', 'MINI') AND challenge_visible;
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
  INSERT INTO scheduled_game_table (game_date, pools_id, topics_id, challenge_id, starts_at) VALUES (v_date, NULL, v_topic, v_challenge, v_start);
  INSERT INTO pools_table (topics_id, challenge_id, pools_locale, pools_starting_at)
  VALUES (v_topic, v_challenge, 'en', v_start) RETURNING pools_id INTO v_pool;
  UPDATE scheduled_game_table SET pools_id = v_pool WHERE game_date = v_date;
  INSERT INTO scheduled_game_pool_table (game_date, pools_id) VALUES (v_date, v_pool) ON CONFLICT DO NOTHING;
  RETURN jsonb_build_object('status', 'Games.ok', 'pools_id', v_pool, 'topics_id', v_topic, 'starts_at', v_start);
END $function$

