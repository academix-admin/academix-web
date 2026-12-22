-- schema:   public
-- function: quiz_reveal_options(p_locale text, p_pools_question_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.quiz_reveal_options(p_locale text, p_pools_question_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_03 (APM: question first). The options of a question already served to the caller, once its
-- reading time has passed, in this player's own order; records when they were shown (the start of
-- the answer clock). Too early: the wait left, no options.
DECLARE
    v_user UUID; v_country TEXT; v_gender TEXT; v_age TEXT;
    v_pool RECORD;
    v_serve RECORD;
    v_question UUID;
    v_type TEXT;
    v_limit NUMERIC;
    v_wait INT;
    v_options JSONB;
BEGIN
    SELECT g.users_id, g.country, g.gender, g.age INTO v_user, v_country, v_gender, v_age FROM public.gate_check(NULL, p_locale) g;
    IF v_user IS NULL THEN
        RETURN jsonb_build_object('status', 'Pool.not_allowed');
    END IF;

    SELECT pt.* INTO v_pool
    FROM pools_question_table pqt JOIN pools_table pt ON pt.pools_id = pqt.pools_id
    WHERE pqt.pools_question_id = p_pools_question_id;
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

    SELECT * INTO v_serve FROM pools_question_serve_table
    WHERE pools_question_id = p_pools_question_id AND users_id = v_user;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('status', 'Options.not_served');
    END IF;

    v_wait := v_serve.reveal_after_ms - (EXTRACT(EPOCH FROM (clock_timestamp() - v_serve.served_at)) * 1000)::INT;
    IF v_serve.revealed_at IS NULL AND v_wait > 0 THEN
        RETURN jsonb_build_object('status', 'Options.too_soon', 'wait_ms', v_wait);
    END IF;

    UPDATE pools_question_serve_table
    SET revealed_at = COALESCE(revealed_at, clock_timestamp())
    WHERE pools_question_id = p_pools_question_id AND users_id = v_user
    RETURNING revealed_at INTO v_serve.revealed_at;

    SELECT pqt.questions_id, qtt.question_type_local_identity, qtit.question_time_value
    INTO v_question, v_type, v_limit
    FROM pools_question_table pqt
    JOIN questions_table qt ON qt.questions_id = pqt.questions_id
    LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
    WHERE pqt.pools_question_id = p_pools_question_id;

    SELECT jsonb_agg(o ORDER BY md5(v_user::text || (o->>'options_id')))
    INTO v_options
    FROM get_pool_question_options(v_country, p_locale, v_gender, v_age, v_user, v_question, v_type) o;

    RETURN jsonb_build_object(
        'status', 'Options.ready',
        'options_data', COALESCE(v_options, '[]'::jsonb),
        'time_left_ms', GREATEST(0, (COALESCE(v_limit, 0) * 1000)::INT - (EXTRACT(EPOCH FROM (clock_timestamp() - v_serve.revealed_at)) * 1000)::INT)
    );
END;
$function$

