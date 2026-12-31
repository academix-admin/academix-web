-- _streak_03 (owner, 31 Dec 2026). A free quiz left half-way opened on "Time's up" when they came back: its question starts again now.
-- A role change that shortened somebody's streak left them past its end, never paid and never starting again: that day is now the last one.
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
  v_climb boolean;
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
  v_climb := EXISTS (SELECT 1 FROM public.feed_quiz_table WHERE share_quiz_id = v_quiz.share_quiz_id AND style = 'climb');   -- [_feed_03] easy first, hard last

  SELECT * INTO v_attempt FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid
   FOR UPDATE;
  IF FOUND THEN
    IF v_attempt.share_attempt_done IS NOT NULL THEN
      RAISE EXCEPTION 'share_already_played';
    END IF;
    -- Resume where they were; the clock of the current question keeps running.
    -- _streak_03: except on a free feed quiz, where nothing is won: a question that ran out while they were away starts again, not on "Time's up".
    IF v_feed AND now() > v_attempt.share_attempt_served + make_interval(secs => greatest(0, v_quiz.share_quiz_seconds - 2)) THEN
      UPDATE public.share_attempt_table SET share_attempt_served = now() + interval '1 second' WHERE share_attempt_id = v_attempt.share_attempt_id RETURNING * INTO v_attempt;
    END IF;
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
      (SELECT array_agg(share_question_id ORDER BY (share_question_id = v_first) IS TRUE DESC, CASE WHEN v_climb THEN share_question_position ELSE random() END) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id),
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

CREATE OR REPLACE FUNCTION public.claim_user_streaks(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result                 JSONB := '{"status": null, "daily_streaks_details": null, "error": null, "called": "3118"}';
    streaks_details        JSONB;
    today_date             DATE        := CURRENT_DATE;
    yesterday_date         DATE        := CURRENT_DATE - INTERVAL '1 day';
    last_streak_date       DATE;
    last_streak_count      INT;
    streak_reached         BOOLEAN;
    current_streak_count   INT         := 1;
    existing_today_record  BOOLEAN     := FALSE;
    reward_data            JSONB;
    expire_time            TIMESTAMPTZ;

    -- Role-driven streak config
    v_paid_amount          NUMERIC;
    v_max_duration         INT;
    v_reward_expires_hour  INT;
BEGIN
    -- _results_06: runs as owner now, so it checks the caller itself (row security no longer does).
    IF auth.uid() IS NULL OR public.is_guest() THEN
        RAISE EXCEPTION 'not_authorized: sign in to claim rewards' USING errcode = '42501';
    END IF;


    -- ── Fetch role-driven streak config for this user ────────────────────────
    SELECT
        rt.roles_streak_amount,
        rt.roles_streak_duration,
        rt.roles_streak_expires
    INTO
        v_paid_amount,
        v_max_duration,
        v_reward_expires_hour
    FROM   public.users_table  ut
    JOIN   public.roles_table  rt ON rt.roles_id = ut.roles_id
    WHERE  ut.users_id = p_user_id;

    -- Fallback if user/role not found
    IF v_max_duration IS NULL THEN
        v_paid_amount         := 0;
        v_max_duration        := 30;
        v_reward_expires_hour := 24;
    END IF;

    -- ── Check if today's record already exists ───────────────────────────────
    SELECT EXISTS(
        SELECT 1 FROM public.daily_streaks_table
        WHERE  users_id    = p_user_id
          AND  streak_date = today_date
    ) INTO existing_today_record;

    -- ── Get most recent streak before today ──────────────────────────────────
    SELECT streak_date, daily_streaks_count
    INTO   last_streak_date, last_streak_count
    FROM   public.daily_streaks_table
    WHERE  users_id    = p_user_id
      AND  streak_date < today_date
      AND  streak_date >= CURRENT_DATE - v_max_duration * INTERVAL '1 day'
    ORDER  BY streak_date DESC
    LIMIT  1;

    IF NOT existing_today_record THEN

        -- ── Calculate streak count ───────────────────────────────────────────
        IF last_streak_date IS NOT NULL THEN
            IF last_streak_date = yesterday_date THEN
                SELECT daily_streaks_reached INTO streak_reached
                FROM   public.daily_streaks_table
                WHERE  users_id    = p_user_id
                  AND  streak_date = yesterday_date;

                -- If yesterday already hit max, reset to 1
                current_streak_count := CASE WHEN streak_reached THEN 1
                                             ELSE last_streak_count + 1 END;
            ELSE
                -- Missed a day — reset
                current_streak_count := 1;
            END IF;
        ELSE
            current_streak_count := 1;
        END IF;

        -- _streak_03: a role change can make the streak shorter than the days they already have. That is a full streak, not day 30 of 28 for ever.
        IF v_max_duration > 0 THEN current_streak_count := least(current_streak_count, v_max_duration); END IF;

        -- ── Insert today's record ────────────────────────────────────────────
        INSERT INTO public.daily_streaks_table (
            users_id,
            daily_streaks_count,
            daily_streaks_reached,
            streak_date,
            daily_streaks_created_at,
            daily_streaks_awarded
        ) VALUES (
            p_user_id,
            current_streak_count,
            current_streak_count = v_max_duration,
            today_date,
            now()::TEXT,
            CASE WHEN current_streak_count = v_max_duration THEN v_paid_amount ELSE 0.0 END
        )
        RETURNING jsonb_build_object(
            'daily_streaks_count',       current_streak_count,
            'daily_streaks_max',         v_max_duration,
            'daily_streaks_date_number', EXTRACT(DOW FROM CURRENT_TIMESTAMP)::INT + 1,
            'daily_streaks_created_at',  now(),
            'daily_streaks_date',        to_char(today_date, 'YYYY-MM-DD'),
            'daily_streaks_status',      'today',
            'daily_streaks_reached',     current_streak_count = v_max_duration,
            'daily_streaks_awarded',     CASE WHEN current_streak_count = v_max_duration THEN v_paid_amount ELSE 0.0 END,
            'redeem_code_details', jsonb_build_object(
                'redeem_code_id',      NULL,
                'redeem_code_value',   NULL,
                'redeem_code_expires', NULL
            )
        ) INTO streaks_details;

        -- ── Issue redeem code if max streak reached ──────────────────────────
        -- _treasury_03: the streak reward comes from the streak pot (part of 30% of game fees); the day counts regardless
        IF current_streak_count = v_max_duration AND v_paid_amount > 0 AND public._credit_pot_left('streak') >= v_paid_amount THEN
            expire_time := NOW() + v_reward_expires_hour * INTERVAL '1 hour';

            SELECT create_reward_redeem_code(
                p_user_id,
                v_paid_amount,
                'STREAK',
                expire_time,
                'STREAK'
            ) INTO reward_data;

            IF (reward_data->>'redeem_code_id')::UUID IS NOT NULL THEN
                UPDATE public.daily_streaks_table
                SET    daily_streaks_rewarded = TRUE,
                       redeem_code_id         = (reward_data->>'redeem_code_id')::UUID
                WHERE  users_id    = p_user_id
                  AND  streak_date = today_date;

                streaks_details := jsonb_set(streaks_details, '{redeem_code_details}', reward_data::JSONB);
            END IF;
        END IF;

        result := jsonb_set(result, '{daily_streaks_details}', streaks_details, false);
        result := jsonb_set(result, '{status}', '"StreaksReward.success"', false);

    ELSE
        -- ── Return existing today record ─────────────────────────────────────
        SELECT jsonb_build_object(
            'daily_streaks_count',       daily_streaks_count,
            'daily_streaks_max',         v_max_duration,
            'daily_streaks_date_number', EXTRACT(DOW FROM CURRENT_TIMESTAMP)::INT + 1,
            'daily_streaks_created_at',  daily_streaks_created_at,
            'daily_streaks_date',        to_char(today_date, 'YYYY-MM-DD'),
            'daily_streaks_status',      'today',
            'daily_streaks_reached',     daily_streaks_reached,
            'daily_streaks_awarded',     daily_streaks_awarded,
            'redeem_code_details', COALESCE(
                (
                    SELECT jsonb_build_object(
                        'redeem_code_id',      rct.redeem_code_id,
                        'redeem_code_value',   rct.redeem_code_value,
                        'redeem_code_expires', rct.redeem_code_expires
                    )
                    FROM redeem_code_table rct
                    WHERE rct.redeem_code_id = dst.redeem_code_id
                ),
                jsonb_build_object(
                    'redeem_code_id',      NULL,
                    'redeem_code_value',   NULL,
                    'redeem_code_expires', NULL
                )
            )
        ) INTO streaks_details
        FROM public.daily_streaks_table dst
        WHERE users_id    = p_user_id
          AND streak_date = today_date;

        result := jsonb_set(result, '{daily_streaks_details}', streaks_details, false);
        result := jsonb_set(result, '{status}', '"StreaksReward.existing"', false);
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"StreaksReward.error"', false);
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
        'daily_streaks_max', greatest(v_max_streak, dst.daily_streaks_count),   -- _streak_03: a day kept under a longer streak is never "30 of 28"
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
