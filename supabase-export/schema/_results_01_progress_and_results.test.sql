-- _results_01 TEST (dry run): creates the new functions inside a transaction, checks them against
-- the quiz records, then raises DRYRUN_OK so NOTHING is kept. Run as the owner after the precheck.
BEGIN;

CREATE OR REPLACE FUNCTION public.get_user_engagement(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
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

    result := jsonb_set(result, '{user_engagement_details}', jsonb_build_object(
      'user_engagement_progress_points_details', get_engagement_level_info_by_points(v.points, p_locale),
      'user_engagement_progress_questions',      v.correct,
      'user_engagement_progress_quiz_count',     v.quizzes,
      'user_engagement_progress_time',           v.time_used,
      'user_engagement_total_time',              v.time_allowed,
      'user_engagement_total_questions',         v.questions,
      'user_engagement_progress_win_count',      v.top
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

CREATE OR REPLACE FUNCTION public.update_user_engagement_progress(p_pool_member_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _results_01: progress is computed from the quiz records by get_user_engagement, so nothing is
-- accumulated here any more. Kept (same signature, same answer) because gamify_pool_quiz still calls
-- it through async_rpc. user_engagement_progress_table is left as it was, read by nothing.
BEGIN
  IF p_pool_member_id IS NULL THEN
    RETURN jsonb_build_object('status', 'error', 'message', 'Invalid input parameters');
  END IF;
  RETURN '{"status": "success"}'::jsonb;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_user_daily_performance(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result JSONB := '{"status": null, "error": null, "user_daily_performance": null, "called": "11500"}';
    quiz_count int;
    total_earning NUMERIC;
BEGIN

    -- Get count of quizzes and total earnings for the user in the last 24 hours
    SELECT  
      COUNT(pmt.pools_members_id),
      COALESCE(SUM(pmt.pools_members_paid_amount) FILTER (WHERE pmt.pools_members_paid_amount > 0), 0)
    INTO quiz_count, total_earning
    FROM pools_members_table pmt 
    LEFT JOIN pools_table pt ON pmt.pools_id = pt.pools_id
    WHERE pmt.users_id = p_user_id
    AND pt.pools_completed_at IS NOT NULL
    -- _results_01: the last 24 hours of FINISHED quizzes (it counted by when the member joined,
    -- so a quiz joined yesterday and finished today was left out).
    AND pt.pools_completed_at >= NOW() - INTERVAL '24 hours';

    -- Build the result JSON
    result := jsonb_set(result, '{user_daily_performance}', jsonb_build_object(
      'daily_performance_for_quiz', quiz_count,
      'daily_performance_for_earning', total_earning
    ), false);
    
    result := jsonb_set(result, '{status}', '"PerformanceStatus.success"', false);

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"PerformanceStatus.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.complete_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  results             JSONB[];
  result              JSONB;
  member              UUID;
  member_rank         INT;
  member_category     TEXT;
  members_size        INT;
  r_id                UUID;
  t_id                UUID;
  price_amount        NUMERIC;
  paid_amount         NUMERIC;
  status              TEXT;
  verify              JSONB;
  transaction_check   BOOLEAN;
  redeemable_check    BOOLEAN;
  sender_profile      JSONB;
  receiver_profile    JSONB;
  transaction_details JSONB;
  pool_data           RECORD;
  unpaid_count        INT;
  members_paid_total  NUMERIC;
  i                   INT;
BEGIN

  -- ── [1] Lock pool row ─────────────────────────────────────────────────────
  SELECT * INTO pool_data
  FROM pools_table
  WHERE pools_id = p_pool_id
  FOR UPDATE;

  IF NOT FOUND THEN RETURN; END IF;

  -- ── [2] Guard: must be rewarded and not yet completed ─────────────────────
  IF pool_data.pools_rewarded_at IS NULL OR pool_data.pools_completed_at IS NOT NULL THEN
    RETURN;
  END IF;

  -- ── [3] Load all members ordered by rank ──────────────────────────────────
  SELECT
    array_agg(
      jsonb_build_object(
        'users_id',       pmt.users_id,
        'rank',           pmt.pools_members_rank,
        'category',       pmt.pools_members_category,
        'amount',         pmt.pools_members_price,
        'paid',           pmt.pools_members_paid_amount,
        'redeemable_id',  pmt.redeemable_id,
        'transaction_id', pmt.transaction_id
      ) ORDER BY pmt.pools_members_rank
    ),
    COUNT(pmt.pools_members_id)
  INTO results, members_size
  FROM pools_members_table pmt
  WHERE pmt.pools_id = pool_data.pools_id;

  IF results IS NULL OR array_length(results, 1) = 0 THEN
    RETURN;
  END IF;

  -- ── [4] Process each member ───────────────────────────────────────────────
  FOR i IN 1..array_length(results, 1) LOOP
    result          := results[i];
    member          := (result->>'users_id')::UUID;
    member_rank     := (result->>'rank')::INT;
    member_category := (result->>'category')::TEXT;
    -- _results_01: no prize is a prize of 0, not a NULL that leaves the member unpaid forever.
    price_amount    := COALESCE((result->>'amount')::NUMERIC, 0);
    paid_amount     := (result->>'paid')::NUMERIC;
    r_id            := (result->>'redeemable_id')::UUID;
    t_id            := (result->>'transaction_id')::UUID;

    -- Reset per-iteration state
    transaction_check   := FALSE;
    redeemable_check    := FALSE;
    transaction_details := NULL;

    -- Skip members already processed (NULL = not yet processed)
    IF paid_amount IS NOT NULL THEN
      CONTINUE;
    END IF;

    -- ── [4a] Verify transaction status ────────────────────────────────────────
    -- t_id present → must be a successful transaction
    -- t_id absent  → redeemable_id presence is sufficient
    IF t_id IS NOT NULL THEN
      SELECT tt.transaction_receiver_status INTO status
      FROM transaction_table tt
      WHERE tt.transaction_id = t_id;

      transaction_check := (status = 'TransactionStatus.success');
    ELSE
      transaction_check := (r_id IS NOT NULL);
    END IF;

    -- ── [4b] Verify redeemable / rule ─────────────────────────────────────────
    -- r_id present → validate against pool rule
    -- r_id absent  → transaction_id presence is sufficient
    IF r_id IS NOT NULL THEN
      SELECT * INTO verify FROM verify_code_rule(
        member,
        r_id,
        jsonb_build_object(
          'category', member_category,
          'rank',     member_rank
        )
      );
      redeemable_check := (verify->'check_data'->>'overall_check')::BOOLEAN = TRUE;
    ELSE
      redeemable_check := (t_id IS NOT NULL);
    END IF;

    -- ── [4c] Determine payout amount ──────────────────────────────────────────
    -- Both checks must pass for a positive payout.
    -- Negative = failure marker — permanent, auditable, admin can reset.
    IF transaction_check = TRUE AND redeemable_check = TRUE THEN
      paid_amount := price_amount;
    ELSE
      paid_amount := -(price_amount);
    END IF;

    -- ── [4d] Resolve payment profiles ─────────────────────────────────────────
    SELECT * INTO receiver_profile FROM create_or_get_academix_profile(member);
    SELECT * INTO sender_profile   FROM create_or_get_wallet_profile(member,'','','','');

    IF sender_profile IS NULL OR receiver_profile IS NULL THEN
      -- Cannot pay without profiles — leave paid_amount NULL for retry
      CONTINUE;
    END IF;

    -- ── [4e] Execute payment for positive amounts ──────────────────────────────
    IF paid_amount > 0 THEN
      SELECT * INTO transaction_details FROM handle_user_payment(
        member,
        (sender_profile->>'payment_profile_id')::UUID,
        (receiver_profile->>'payment_profile_id')::UUID,
        paid_amount,
        'TransactionType.participation',
        'en',
        '', '', '', ''
      );
    END IF;

    -- ── [4f] Record result ─────────────────────────────────────────────────────
    --
    -- paid_amount < 0 → verification failed — record failure marker immediately.
    --                   Skipped on all future retries. Admin can reset to NULL.
    --
    -- paid_amount > 0 → record only on confirmed Payment.success.
    --                   If handle_user_payment fails unexpectedly,
    --                   paid_amount stays NULL and member is retried next run.
    -- _results_01: a 0-coin prize is recorded as 0. It matched neither branch, so the member stayed
    -- unpaid and the pool never completed (missing from history, the last 24 hours and progress).
    IF paid_amount <= 0 THEN

      UPDATE pools_members_table
      SET pools_members_paid_amount = paid_amount
      WHERE pools_id = pool_data.pools_id AND users_id = member;

    ELSIF paid_amount > 0
      AND (transaction_details->'transaction_details'->>'transaction_id')::UUID IS NOT NULL
      AND (transaction_details->>'status')::TEXT = 'Payment.success'
    THEN

      -- Link participation transaction back to this pool
      UPDATE transaction_table
      SET pools_id = p_pool_id
      WHERE transaction_id =
        (transaction_details->'transaction_details'->>'transaction_id')::UUID;

      UPDATE pools_members_table
      SET pools_members_paid_amount = paid_amount
      WHERE pools_id = pool_data.pools_id AND users_id = member;

    END IF;

  END LOOP;

  -- ── [5] Mark pool complete only when all members are processed ────────────
  --
  --    Any member with paid_amount IS NULL means retry is still needed.
  --    Negative amounts are processed — they do not block completion.
  SELECT COUNT(*) INTO unpaid_count
  FROM pools_members_table
  WHERE pools_id = p_pool_id
    AND pools_members_paid_amount IS NULL;

  IF unpaid_count = 0 THEN

    -- Sum only positive paid amounts — negative = failed verification,
    -- not a real payment, excluded from the financial summary.
    SELECT COALESCE(SUM(pools_members_paid_amount), 0) INTO members_paid_total
    FROM pools_members_table
    WHERE pools_id = p_pool_id
      AND pools_members_paid_amount > 0;

    UPDATE pools_table
    SET
      pools_completed_at = clock_timestamp(),
      -- Record total actually paid to players (positive amounts only)
      pools_members_paid = members_paid_total
    WHERE pools_id = pool_data.pools_id;

  END IF;

END;
$function$;

CREATE OR REPLACE FUNCTION public.rank_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    pool_data RECORD;
BEGIN

    -- ── [1] Lock pool row and load state ──────────────────────────────────────
    -- FOR UPDATE ensures only one caller ranks this pool at a time.
    -- The second caller will wait here, then re-evaluate the guard below
    -- after the first caller commits.
    SELECT * INTO pool_data
    FROM pools_table
    WHERE pools_id = p_pool_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    -- ── [2] Guard: must be graded and not yet ranked ──────────────────────────
    IF pool_data.pools_graded_at IS NULL OR pool_data.pools_ranked_at IS NOT NULL THEN
        RETURN;
    END IF;

    -- ── [3] Assign ranks in a single set-based UPDATE ─────────────────────────
    -- ROW_NUMBER() produces a gapless 1-based rank matching the sort criteria.
    -- No array allocation, no per-row loop — scales to any pool size.
    UPDATE pools_members_table pmt
    SET pools_members_rank = ranking.rank
    FROM (
        SELECT
            users_id,
            ROW_NUMBER() OVER (
                ORDER BY
                    pools_completed_question_tracker_size DESC,
                    -- _results_01: someone who answered nothing no longer wins a tie on time (their
                    -- time is 0) over someone who answered and got as many right.
                    (NOT EXISTS (
                        SELECT 1 FROM question_tracker_table qtt
                        JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
                        WHERE pqt.pools_id = p_pool_id AND qtt.users_id = pools_members_table.users_id
                    )) ASC,
                    pools_completed_question_tracker_time ASC,
                    sort_created_id                       ASC
            ) AS rank
        FROM pools_members_table
        WHERE pools_id = p_pool_id
    ) ranking
    WHERE pmt.pools_id  = p_pool_id
      AND pmt.users_id  = ranking.users_id;

    -- ── [4] Mark pool as ranked ───────────────────────────────────────────────
    -- clock_timestamp() used instead of now() so the timestamp reflects
    -- actual wall time of completion, not transaction start time.
    UPDATE pools_table
    SET pools_ranked_at = clock_timestamp()
    WHERE pools_id = p_pool_id;

END;
$function$;

CREATE OR REPLACE FUNCTION public.rank_pool_quiz()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  results JSONB[]; 
  result JSONB;
  rank INT;
  member UUID;
BEGIN
    
    IF NEW.pools_graded_at IS NULL OR NEW.pools_ranked_at IS NOT NULL THEN 
      RETURN NULL;
    END IF;
     
    -- Get all results ordered by: size DESC, time ASC, sort_created_id ASC
    SELECT array_agg(
      jsonb_build_object(
        'users_id', pmt.users_id,
        'size', pmt.pools_completed_question_tracker_size,
        'time', pmt.pools_completed_question_tracker_time,
        'sort', pmt.sort_created_id
      ) ORDER BY 
        pmt.pools_completed_question_tracker_size DESC,  -- Highest score first
        (NOT EXISTS (                                    -- _results_01: no-shows after those who answered
            SELECT 1 FROM question_tracker_table qtt
            JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
            WHERE pqt.pools_id = NEW.pools_id AND qtt.users_id = pmt.users_id
        )) ASC,
        pmt.pools_completed_question_tracker_time ASC,   -- Fastest time for same score
        pmt.sort_created_id ASC                         -- Earliest join for same score+time
    ) INTO results
    FROM pools_members_table pmt
    WHERE pmt.pools_id = NEW.pools_id;

    -- Assign ranks based on array position (already ordered)
    FOR i IN 1..array_length(results, 1) LOOP
      result := results[i];
      member := (result->>'users_id')::UUID;
      rank := i;  -- Rank = array index (1-based)
   
      UPDATE pools_members_table 
      SET pools_members_rank = rank
      WHERE pools_id = NEW.pools_id AND users_id = member;
    END LOOP;
    
    -- Mark pool as ranked
    UPDATE pools_table 
    SET pools_ranked_at = NOW()
    WHERE pools_id = NEW.pools_id;

    RETURN NULL;
END;
$function$;

DO $test$
DECLARE
  u uuid;
  e jsonb;
  quizzes int;
  top int;
  points numeric;
BEGIN
  -- The member with the most finished quizzes.
  SELECT m.users_id INTO u
  FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id
  WHERE p.pools_completed_at IS NOT NULL
  GROUP BY m.users_id ORDER BY count(*) DESC LIMIT 1;
  IF u IS NULL THEN RAISE EXCEPTION 'no finished quizzes to test with'; END IF;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  e := get_user_engagement('en');
  IF e->>'status' <> 'EngagementStatus.success' THEN RAISE EXCEPTION 'engagement failed: %', e; END IF;

  SELECT count(*), count(*) FILTER (WHERE m.pools_members_category = 'Position.top'), COALESCE(sum(m.pools_members_points), 0)
  INTO quizzes, top, points
  FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id
  WHERE m.users_id = u AND p.pools_completed_at IS NOT NULL;

  IF (e->'user_engagement_details'->>'user_engagement_progress_quiz_count')::int <> quizzes THEN RAISE EXCEPTION 'quiz count % <> %', e, quizzes; END IF;
  IF (e->'user_engagement_details'->>'user_engagement_progress_win_count')::int <> top THEN RAISE EXCEPTION 'top count % <> %', e, top; END IF;
  IF (e->'user_engagement_details'->'user_engagement_progress_points_details'->>'current_points')::numeric <> points THEN RAISE EXCEPTION 'points % <> %', e, points; END IF;
  IF top > quizzes THEN RAISE EXCEPTION 'more Top finishes than quizzes'; END IF;

  -- No caller: zeros, not an error, and nobody else's records.
  PERFORM set_config('request.jwt.claims', '{}', true);
  e := get_user_engagement('en');
  IF (e->'user_engagement_details'->>'user_engagement_progress_quiz_count')::int <> 0 THEN RAISE EXCEPTION 'anonymous call saw records'; END IF;

  -- The accumulator writes nothing now.
  IF (update_user_engagement_progress(gen_random_uuid())->>'status') <> 'success' THEN RAISE EXCEPTION 'update answer changed'; END IF;

  RAISE EXCEPTION 'DRYRUN_OK quizzes=% top=% points=%', quizzes, top, points;
END
$test$;

ROLLBACK;
