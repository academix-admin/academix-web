-- _results_01 ROLLBACK: restores the definitions from the mirror (supabase-export/functions/public).
BEGIN;

CREATE OR REPLACE FUNCTION public.get_user_engagement(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result JSONB := '{"status": null, "error": null, "user_engagement_details": null, "called": "10200"}';
    user_engagement_details JSONB;
BEGIN
    


    SELECT  json_build_object(
      'user_engagement_progress_points_details',get_engagement_level_info_by_points(upt.user_engagement_progress_points,p_locale),
      'user_engagement_progress_questions',upt.user_engagement_progress_questions,
      'user_engagement_progress_quiz_count',upt.user_engagement_progress_quiz_count,
      'user_engagement_progress_time',upt.user_engagement_progress_time,
      'user_engagement_total_time',upt.user_engagement_total_time,
      'user_engagement_total_questions',upt.user_engagement_total_questions,
      'user_engagement_progress_win_count',upt.user_engagement_progress_win_count
    )  
    INTO user_engagement_details
    FROM user_engagement_progress_table upt 
    WHERE upt.users_id = p_user_id;

    IF user_engagement_details IS NULL THEN 
       user_engagement_details := json_build_object(
      'user_engagement_progress_points_details', get_engagement_level_info_by_points(0,p_locale),
      'user_engagement_progress_questions',0,
      'user_engagement_progress_quiz_count',0,
      'user_engagement_progress_time',0,
      'user_engagement_total_time', 0,
      'user_engagement_total_questions', 0,
      'user_engagement_progress_win_count', 0      
    );  
    END IF;

    -- 5. Return the result
    result := jsonb_set(result, '{user_engagement_details}', to_jsonb(user_engagement_details), false);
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
DECLARE
  o_questions INT;
  o_points NUMERIC;
  o_time NUMERIC;
  o_quiz INT;
  o_sort_id TEXT;
  o_t_questions NUMERIC;
  o_t_quiz NUMERIC;
  o_t_time NUMERIC;

  user_id UUID;
  n_questions INT;
  n_points NUMERIC;
  n_time NUMERIC;
  n_quiz NUMERIC;
  n_pool_id UUID;
  n_sort_id TEXT;
  n_t_questions NUMERIC;
  n_t_quiz NUMERIC;
  n_t_time NUMERIC;

  v_result JSONB := '{"status": "success"}';
BEGIN
  -- Validate input
  IF p_pool_member_id IS NULL THEN
    RETURN jsonb_build_object('status', 'error', 'message', 'Invalid input parameters');
  END IF;

  -- Fetch new pool data
  SELECT pmt.users_id,
         pt.sort_updated_id,
         pmt.pools_id,
         pmt.pools_members_points,
         pmt.pools_completed_question_tracker_size,
         pmt.pools_completed_question_tracker_time,
         pt.pools_duration,
         (SELECT COUNT(*) FROM pools_question_table pqt WHERE pqt.pools_id = pt.pools_id),
         CASE WHEN pmt.pools_members_category = 'Position.top' THEN 1 ELSE 0 END,
         1
  INTO user_id,
       n_sort_id,
       n_pool_id,
       n_points,
       n_questions,
       n_time,
       n_t_time,
       n_t_questions,
       n_t_quiz,
       n_quiz
  FROM pools_members_table pmt
  LEFT JOIN pools_table pt ON pt.pools_id = pmt.pools_id
  WHERE pmt.pools_members_id = p_pool_member_id;

  IF user_id IS NULL THEN
    RETURN jsonb_build_object('status', 'error', 'message', 'No User Found');
  END IF;

  -- Fetch existing progress
  SELECT pt.sort_updated_id,
         upt.user_engagement_progress_questions,
         upt.user_engagement_progress_points,
         upt.user_engagement_progress_time,
         upt.user_engagement_progress_win_count,
         upt.user_engagement_total_time,
         upt.user_engagement_progress_quiz_count,
         upt.user_engagement_total_questions
  INTO o_sort_id,
       o_questions,
       o_points,
       o_time,
       o_quiz,
       o_t_time,
       o_t_quiz,
       o_t_questions
  FROM user_engagement_progress_table upt
  LEFT JOIN pools_table pt ON pt.pools_id = upt.pools_id
  WHERE upt.users_id = user_id
    AND upt.pools_id = n_pool_id;

  IF o_sort_id IS NULL THEN
    -- Insert new record (if no previous entry)
    INSERT INTO user_engagement_progress_table (
      users_id,
      pools_id,
      user_engagement_progress_questions,
      user_engagement_progress_points,
      user_engagement_progress_time,
      user_engagement_progress_win_count,
      user_engagement_progress_quiz_count,
      user_engagement_total_time,
      user_engagement_total_questions
    ) VALUES (
      user_id,
      n_pool_id,
      COALESCE(n_questions, 0),
      COALESCE(n_points, 0),
      COALESCE(n_time, 0),
      COALESCE(n_quiz, 0),
      COALESCE(n_t_quiz, 0),
      COALESCE(n_t_time, 0),
      COALESCE(n_t_questions, 0)
    )
    ON CONFLICT (users_id) DO NOTHING;  -- graceful handling of unique constraint
  ELSE
    -- Update if the new sort is more recent
    IF n_sort_id > o_sort_id THEN
      UPDATE user_engagement_progress_table
      SET
        pools_id = n_pool_id,
        user_engagement_progress_questions = COALESCE(n_questions, 0) + COALESCE(o_questions, 0),
        user_engagement_progress_points = COALESCE(n_points, 0) + COALESCE(o_points, 0),
        user_engagement_progress_time = COALESCE(n_time, 0) + COALESCE(o_time, 0),
        user_engagement_progress_quiz_count = COALESCE(n_t_quiz, 0) + COALESCE(o_t_quiz, 0),
        user_engagement_progress_win_count = COALESCE(n_quiz, 0) + COALESCE(o_quiz, 0),
        user_engagement_total_time = COALESCE(n_t_time, 0) + COALESCE(o_t_time, 0),
        user_engagement_total_questions = COALESCE(n_t_questions, 0) + COALESCE(o_t_questions, 0)
      WHERE users_id = user_id;
    END IF;
  END IF;

  RETURN v_result;

EXCEPTION
  WHEN OTHERS THEN
    RETURN jsonb_build_object('status', 'error', 'message', SQLERRM);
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
    AND pmt.pools_members_created_at::TIMESTAMPTZ BETWEEN (NOW() - INTERVAL '24 Hours') AND NOW();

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
    price_amount    := (result->>'amount')::NUMERIC;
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
    IF paid_amount < 0 THEN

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

COMMIT;
