-- _rewards_01 TEST (dry run).
BEGIN;

-- The rule, in one place.
CREATE OR REPLACE FUNCTION public._level_credit_rules()
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT '{"per_level": 50, "days": 7}'::jsonb $function$;

-- One row per level a person has been credited for. `baseline` rows mark the level each existing
-- account was already at when this shipped (no credit for levels reached before), so only levels
-- reached from now on pay.
CREATE TABLE IF NOT EXISTS public.level_credit_table (
  users_id       uuid        NOT NULL,
  level          int         NOT NULL,
  amount         numeric     NOT NULL DEFAULT 0,
  redeem_code_id uuid,
  baseline       boolean     NOT NULL DEFAULT false,
  created_at     timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (users_id, level)
);
ALTER TABLE public.level_credit_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.level_credit_table FROM PUBLIC, anon, authenticated;

-- A person's level now, from the finished games (the same sum get_user_engagement shows).
CREATE OR REPLACE FUNCTION public._user_level(p_user uuid)
 RETURNS int
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT COALESCE((get_engagement_level_info_by_points(COALESCE((
    SELECT SUM(pmt.pools_members_points)
    FROM pools_members_table pmt
    JOIN pools_table pt ON pt.pools_id = pmt.pools_id
    WHERE pmt.users_id = p_user AND pt.pools_completed_at IS NOT NULL), 0), 'en')->>'engagement_levels_id')::int, 1)
$function$;
REVOKE ALL ON FUNCTION public._user_level(uuid) FROM PUBLIC, anon, authenticated;

-- A play-credit code for a person (as _invite_credit, with its source named).
CREATE OR REPLACE FUNCTION public._play_credit(p_user uuid, p_amount numeric, p_title text, p_expires timestamp with time zone, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_out jsonb; v_try int := 0;
BEGIN
  LOOP
    BEGIN
      INSERT INTO public.redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id,
                                            redeem_code_visible, redeem_code_expires, redeem_code_source)
      VALUES (upper(left(p_title, 7)) || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 9)), p_amount, p_title, p_user,
              FALSE, p_expires, p_source)
      RETURNING jsonb_build_object('redeem_code_id', redeem_code_id, 'redeem_code_value', redeem_code_value, 'redeem_code_expires', redeem_code_expires)
      INTO v_out;
      RETURN v_out;
    EXCEPTION WHEN unique_violation THEN
      v_try := v_try + 1;
      IF v_try > 5 THEN RAISE; END IF;
    END;
  END LOOP;
END;
$function$;
REVOKE ALL ON FUNCTION public._play_credit(uuid, numeric, text, timestamp with time zone, text) FROM PUBLIC, anon, authenticated;

-- Pays every level reached since the last one credited: level x 50, valid 7 days. Idempotent (one
-- row per level, under a per-person lock). Called by gamify_pool_quiz after each finished game.
CREATE OR REPLACE FUNCTION public.apply_level_credit(p_user uuid)
 RETURNS int
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  v_rules jsonb := public._level_credit_rules();
  v_per   numeric := (public._level_credit_rules()->>'per_level')::numeric;
  v_level int;
  v_last  int;
  v_code  jsonb;
  v_n     int := 0;
BEGIN
  IF p_user IS NULL OR v_per <= 0 THEN
    RETURN 0;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('level_credit:' || p_user::text));
  v_level := public._user_level(p_user);
  SELECT COALESCE(MAX(level), 1) INTO v_last FROM level_credit_table WHERE users_id = p_user;
  FOR l IN (v_last + 1)..v_level LOOP
    v_code := public._play_credit(p_user, l * v_per, 'LEVEL', now() + (v_rules->>'days')::int * INTERVAL '1 day', 'LEVEL');
    INSERT INTO level_credit_table (users_id, level, amount, redeem_code_id)
    VALUES (p_user, l, l * v_per, (v_code->>'redeem_code_id')::uuid);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public.apply_level_credit(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_level_credit(uuid) TO service_role;

-- The caller's streak length and what a full streak pays (their role's), as claim_user_streaks uses.
CREATE OR REPLACE FUNCTION public._my_streak_config()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object('duration', NULLIF(rt.roles_streak_duration, 0), 'amount', rt.roles_streak_amount)
  FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id
  WHERE ut.users_id = auth.uid()
$function$;
REVOKE ALL ON FUNCTION public._my_streak_config() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._my_streak_config() TO authenticated, service_role;

-- Existing accounts start at the level they are at (no credit for levels reached before this).
INSERT INTO public.level_credit_table (users_id, level, amount, baseline)
SELECT u.users_id, public._user_level(u.users_id), 0, TRUE
FROM public.users_table u
WHERE public._user_level(u.users_id) > 1
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION public.gamify_pool_quiz(p_pool_id uuid, jwt_token text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  results JSONB[]; 
  result JSONB;
  member UUID;
  member_id UUID;
  member_rank INT;
  member_category TEXT;
  pool_data RECORD;
BEGIN

    SELECT * INTO pool_data FROM pools_table WHERE pools_id = p_pool_id FOR UPDATE;
    
    IF NOT FOUND OR pool_data.pools_paid_at IS NULL OR pool_data.pools_gamified_at IS NOT NULL THEN 
      RETURN;
    END IF;
     
    -- Get all members 
    SELECT array_agg(
      jsonb_build_object(
        'users_id', pmt.users_id,
        'member_id',pmt.pools_members_id,
        'rank', pmt.pools_members_rank,
        'category',pmt.pools_members_category
      )                    
    ) INTO results
    FROM pools_members_table pmt
    WHERE pmt.pools_id = p_pool_id;

    -- _results_02: a pool with no members is just marked (array_length of an empty array is NULL).
    FOR i IN 1..COALESCE(array_length(results, 1), 0) LOOP
      result := results[i];
      member_id := (result->>'member_id')::UUID;
      member := (result->>'users_id')::UUID;
      member_rank := (result->>'rank')::INT;  
      member_category := (result->>'category')::TEXT;


      -- _results_02: missions and achievements in this transaction (they were fire-and-forget
      -- async_rpc calls, and the pool was marked gamified whether or not they landed). Progress is
      -- no longer sent: get_user_engagement reads the quiz records (_results_01).
      PERFORM public.apply_mission_progress(
            member,
            jsonb_build_object('types', to_jsonb(array['MissionType.first_quiz']))
      );
      PERFORM public.apply_achievements_progress(
            member,
            jsonb_build_object(
              'types', to_jsonb(array['AchievementType.first_top']),
              'rank_category', member_category
            )
      );

      -- _rewards_01: a new level pays play credit (level x 50, valid 7 days). Its own block, so a
      -- credit that fails never stops this game's other rewards; the next game catches it up.
      BEGIN
        PERFORM public.apply_level_credit(member);
      EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'gamify_pool_quiz: level credit for % failed: %', member, SQLERRM;
      END;

    END LOOP;

    -- _invite_01: the inviters' share of this pool's charge and the first-paid-quiz credits, in this
    -- transaction (idempotent per pool and friend).
    PERFORM public.apply_invite_progress(p_pool_id);

    -- Mark pool as gamified
    UPDATE pools_table 
    SET pools_gamified_at = clock_timestamp()
    WHERE pools_id = pool_data.pools_id;

    RETURN;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_user_engagement(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_01: computed from the quiz records (pools_members_table for finished pools), the same
-- source as the quiz history, instead of user_engagement_progress_table, which an accumulator fed
-- by fire-and-forget async_rpc calls kept behind (lost updates). Only the caller's rows (auth.uid()).
-- Keys and meanings unchanged:
--   progress_points -> the level (sum of pools_members_points)
--   progress_questions / total_questions -> correct answers / questions in those pools
--   progress_time / total_time -> time spent answering / time allowed
--   progress_quiz_count -> quizzes finished; progress_win_count -> finished in Top (Position.top)
DECLARE
    p_user_id uuid := auth.uid();
    result JSONB := '{"status": null, "error": null, "user_engagement_details": null, "called": "10200"}';
    v RECORD;
    v_info JSONB;  -- _rewards_01
BEGIN
    SELECT
      COALESCE(SUM(pmt.pools_members_points), 0)                    AS points,
      COALESCE(SUM(pmt.pools_completed_question_tracker_size), 0)   AS correct,
      COALESCE(SUM(q.question_count), 0)                            AS questions,
      COALESCE(SUM(pmt.pools_completed_question_tracker_time), 0)   AS time_used,
      COALESCE(SUM(pt.pools_duration), 0)                           AS time_allowed,
      COUNT(pmt.pools_members_id)                                   AS quizzes,
      COUNT(pmt.pools_members_id) FILTER (WHERE pmt.pools_members_category = 'Position.top') AS top
    INTO v
    FROM pools_members_table pmt
    JOIN pools_table pt ON pt.pools_id = pmt.pools_id
    LEFT JOIN LATERAL (
      SELECT COUNT(*) AS question_count FROM pools_question_table pqt WHERE pqt.pools_id = pmt.pools_id
    ) q ON TRUE
    WHERE p_user_id IS NOT NULL
      AND pmt.users_id = p_user_id
      AND pt.pools_completed_at IS NOT NULL;

    v_info := get_engagement_level_info_by_points(v.points, p_locale);
    result := jsonb_set(result, '{user_engagement_details}', jsonb_build_object(
      'user_engagement_progress_points_details', v_info,
      'user_engagement_progress_questions',      v.correct,
      'user_engagement_progress_quiz_count',     v.quizzes,
      'user_engagement_progress_time',           v.time_used,
      'user_engagement_total_time',              v.time_allowed,
      'user_engagement_total_questions',         v.questions,
      'user_engagement_progress_win_count',      v.top,
      -- _rewards_01: the play credit your latest level gave (a code, valid 7 days), and what the
      -- next level pays. Home's level card shows both.
      'user_engagement_level_credit', (
        SELECT jsonb_build_object(
          'level', lc.level,
          'amount', lc.amount,
          'redeem_code_id', rct.redeem_code_id,
          'redeem_code_value', rct.redeem_code_value,
          'redeem_code_expires', rct.redeem_code_expires,
          'used', (NOT rct.redeem_code_active) OR EXISTS (SELECT 1 FROM redeemable_table rt WHERE rt.redeem_code_id = rct.redeem_code_id),
          'expired', rct.redeem_code_expires IS NOT NULL AND rct.redeem_code_expires <= now()
        )
        FROM level_credit_table lc
        JOIN redeem_code_table rct ON rct.redeem_code_id = lc.redeem_code_id
        WHERE p_user_id IS NOT NULL AND lc.users_id = p_user_id AND NOT lc.baseline
        ORDER BY lc.level DESC
        LIMIT 1
      ),
      'user_engagement_next_level_credit',
        CASE WHEN v_info->>'next_engagement_levels_id' IS NULL THEN NULL
             ELSE (v_info->>'next_engagement_levels_id')::numeric * (public._level_credit_rules()->>'per_level')::numeric END
    ), false);
    result := jsonb_set(result, '{status}', '"EngagementStatus.success"', false);
    RETURN result;
EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"EngagementStatus.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_user_streaks(p_locale text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_user_id uuid := auth.uid();
    v_sun_date DATE;
    v_today DATE := CURRENT_DATE;
    v_max_streak INT := 30;
    v_cfg JSONB;  -- _rewards_01
BEGIN
    -- _rewards_01: the streak is as long as the caller's role says (claim_user_streaks already
    -- counts by it; this said 30 for everyone), and says what a full streak pays.
    v_cfg := public._my_streak_config();
    v_max_streak := COALESCE((v_cfg->>'duration')::int, 30);

    -- Calculate the most recent Sunday
    v_sun_date := v_today - (EXTRACT(DOW FROM v_today)::int * INTERVAL '1 day');

    RETURN QUERY
    SELECT jsonb_build_object(
        'daily_streaks_count', COALESCE(dst.daily_streaks_count, 0),
        'daily_streaks_max', v_max_streak,
        'daily_streaks_reward', (v_cfg->>'amount')::numeric,
        'daily_streaks_date_number', EXTRACT(DOW FROM days.day)::int + 1,
        'daily_streaks_created_at', dst.daily_streaks_created_at,
        'daily_streaks_date', to_char(days.day, 'YYYY-MM-DD'),
        'daily_streaks_status',
            CASE
                WHEN days.day < v_today AND dst.daily_streaks_created_at IS NULL THEN 'missed'
                WHEN days.day < v_today AND dst.daily_streaks_created_at IS NOT NULL THEN 'saved'
                WHEN days.day > v_today AND dst.daily_streaks_created_at IS NULL THEN 'future'
                ELSE 'today'
            END,
        'daily_streaks_reached', COALESCE(dst.daily_streaks_reached,FALSE),
        'daily_streaks_awarded', COALESCE(dst.daily_streaks_awarded,0.0)::NUMERIC,
        'redeem_code_details', jsonb_build_object(
            'redeem_code_id', rct.redeem_code_id,
            'redeem_code_value', rct.redeem_code_value,
            'redeem_code_expires', rct.redeem_code_expires
        )
    )
    FROM generate_series(v_sun_date, v_sun_date + interval '6 days', interval '1 day') AS days(day)
    LEFT JOIN public.daily_streaks_table dst
      ON dst.streak_date = days.day
     AND dst.users_id = p_user_id
     LEFT JOIN redeem_code_table rct ON rct.redeem_code_id = dst.redeem_code_id
    ORDER BY days.day;
END;
$function$;

DO $test$
DECLARE v_user UUID; v_level INT; v_n INT; v_code RECORD; r JSONB; s JSONB; v_cfg RECORD; v_base INT;
BEGIN
  SELECT count(*) INTO v_base FROM level_credit_table WHERE baseline;
  -- The person with the most points, pretending their last credited level is one below.
  SELECT pmt.users_id INTO v_user FROM pools_members_table pmt JOIN pools_table pt ON pt.pools_id = pmt.pools_id
  WHERE pt.pools_completed_at IS NOT NULL GROUP BY pmt.users_id ORDER BY sum(pmt.pools_members_points) DESC LIMIT 1;
  v_level := _user_level(v_user);
  DELETE FROM level_credit_table WHERE users_id = v_user;
  IF v_level > 1 THEN
    INSERT INTO level_credit_table (users_id, level, baseline) VALUES (v_user, v_level - 1, TRUE);
  END IF;
  v_n := apply_level_credit(v_user);
  IF v_n <> (CASE WHEN v_level > 1 THEN 1 ELSE 0 END) THEN RAISE EXCEPTION 'TEST: expected one credit, got %', v_n; END IF;
  IF apply_level_credit(v_user) <> 0 THEN RAISE EXCEPTION 'TEST: paid twice'; END IF;
  SELECT rct.* INTO v_code FROM level_credit_table lc JOIN redeem_code_table rct ON rct.redeem_code_id = lc.redeem_code_id
  WHERE lc.users_id = v_user AND lc.level = v_level;
  IF v_level > 1 AND (v_code.redeem_code_amount <> v_level * 50 OR v_code.redeem_code_source <> 'LEVEL'
     OR v_code.redeem_code_expires < now() + INTERVAL '6 days 23 hours' OR v_code.redeem_code_expires > now() + INTERVAL '7 days 1 minute') THEN
    RAISE EXCEPTION 'TEST: wrong code %', row_to_json(v_code);
  END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
  r := get_user_engagement('en');
  IF r->>'status' <> 'EngagementStatus.success' THEN RAISE EXCEPTION 'TEST: engagement %', r; END IF;
  IF v_level > 1 AND (r->'user_engagement_details'->'user_engagement_level_credit'->>'amount')::numeric <> v_level * 50 THEN
    RAISE EXCEPTION 'TEST: level credit not shown %', r;
  END IF;
  SELECT NULLIF(rt.roles_streak_duration, 0) AS dur, rt.roles_streak_amount AS amt INTO v_cfg
  FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id WHERE ut.users_id = v_user;
  SELECT x INTO s FROM get_user_streaks('en') x LIMIT 1;
  IF (s->>'daily_streaks_max')::int <> COALESCE(v_cfg.dur, 30) OR (s->>'daily_streaks_reward')::numeric IS DISTINCT FROM v_cfg.amt THEN
    RAISE EXCEPTION 'TEST: streak config % vs %', s, row_to_json(v_cfg);
  END IF;
  RAISE EXCEPTION 'DRYRUN_OK baselines=% level=% credit=% next=% streak_max=% streak_reward=%', v_base, v_level,
    r->'user_engagement_details'->'user_engagement_level_credit'->>'amount',
    r->'user_engagement_details'->>'user_engagement_next_level_credit', s->>'daily_streaks_max', s->>'daily_streaks_reward';
END
$test$;
ROLLBACK;
