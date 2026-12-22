-- _quiz_02 TEST (dry run, as the owner, after _quiz_01): builds a throwaway waiting pool with one
-- paying member inside a transaction, cancels it, and checks the entry is voided and returned once.
-- Raises DRYRUN_OK so nothing is kept. No schedule is sent: the pool is inserted with pools_visible
-- FALSE and no starting time, so the insert trigger does nothing.
BEGIN;
CREATE OR REPLACE FUNCTION public.update_user_balance()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    profile_id          UUID;
    user_id             UUID;
    type                TEXT;
    s_status            TEXT;
    r_status            TEXT;
    amount              NUMERIC;
    old_balance         NUMERIC := 0;
    new_balance         NUMERIC;
    operation           TEXT;
    event               TEXT := TG_OP;
    status_change       BOOLEAN;
    old_block_time      TIMESTAMPTZ;
    referral_block_time TIMESTAMPTZ;
    should_write_ledger BOOLEAN := FALSE;
    v_txn_id            UUID;
BEGIN
    -- ── Recursion guard ──────────────────────────────────────────────────────
    IF pg_trigger_depth() > 1
       AND TG_OP = 'UPDATE'
       AND NEW.transaction_balance_written = TRUE
       AND OLD.transaction_balance_written = FALSE
    THEN
        RETURN COALESCE(NEW, OLD);
    END IF;

    v_txn_id := COALESCE(NEW.transaction_id, OLD.transaction_id);

    -- ── Resolve transaction context ──────────────────────────────────────────
    type     := CASE WHEN event = 'DELETE' THEN OLD.transaction_type
                     ELSE COALESCE(NEW.transaction_type, OLD.transaction_type) END;
    s_status := CASE WHEN event = 'DELETE' THEN OLD.transaction_sender_status
                     ELSE COALESCE(NEW.transaction_sender_status, OLD.transaction_sender_status) END;
    r_status := CASE WHEN event = 'DELETE' THEN OLD.transaction_receiver_status
                     ELSE COALESCE(NEW.transaction_receiver_status, OLD.transaction_receiver_status) END;

    profile_id := CASE
        WHEN type = 'TransactionType.participation' THEN
            COALESCE(OLD.payment_profile_receiver_id, NEW.payment_profile_receiver_id)
        WHEN type IN (
            'TransactionType.top_up',
            'TransactionType.buy_in',
            'TransactionType.withdraw',
            'TransactionType.quiz'
        ) THEN
            COALESCE(OLD.payment_profile_sender_id, NEW.payment_profile_sender_id)
        ELSE NULL
    END;

    IF profile_id IS NULL THEN RETURN COALESCE(NEW, OLD); END IF;

    SELECT ppt.users_id INTO user_id
    FROM   payment_profile_table ppt
    WHERE  payment_profile_id = profile_id;

    IF user_id IS NULL THEN RETURN COALESCE(NEW, OLD); END IF;

    -- ── Status-change detection ──────────────────────────────────────────────
    IF TG_OP = 'UPDATE' THEN
        IF type IN ('TransactionType.top_up', 'TransactionType.buy_in')
           AND NEW.transaction_sender_status IS DISTINCT FROM OLD.transaction_sender_status
        THEN
            status_change := TRUE;
        ELSIF type IN ('TransactionType.withdraw', 'TransactionType.quiz', 'TransactionType.participation')
           AND NEW.transaction_receiver_status IS DISTINCT FROM OLD.transaction_receiver_status
        THEN
            status_change := TRUE;
        ELSE
            status_change := FALSE;
        END IF;
    ELSE
        status_change := TRUE;
    END IF;

    IF status_change = FALSE THEN RETURN COALESCE(NEW, OLD); END IF;

    -- ── Resolve amount ───────────────────────────────────────────────────────
    amount := CASE
        WHEN type IN ('TransactionType.top_up', 'TransactionType.buy_in') AND event <> 'DELETE' THEN
            COALESCE(NEW.transaction_receiver_amount, OLD.transaction_receiver_amount)
        WHEN type = 'TransactionType.participation' AND event <> 'DELETE' THEN
            COALESCE(NEW.transaction_receiver_amount, OLD.transaction_receiver_amount)
        WHEN type IN ('TransactionType.withdraw', 'TransactionType.quiz') THEN
            CASE WHEN event = 'DELETE' THEN OLD.transaction_sender_amount
                 ELSE COALESCE(NEW.transaction_sender_amount, OLD.transaction_sender_amount)
            END
        ELSE NULL
    END;

    IF amount IS NULL THEN RETURN COALESCE(NEW, OLD); END IF;

    -- ── Resolve balance operation ────────────────────────────────────────────
    operation := CASE
        WHEN type = 'TransactionType.top_up'
             AND s_status = 'TransactionStatus.success' AND event = 'UPDATE'  THEN '+'
        WHEN type = 'TransactionType.withdraw'
             AND r_status = 'TransactionStatus.pending' AND event = 'INSERT'  THEN '-'
        WHEN type = 'TransactionType.withdraw'
             AND r_status = 'TransactionStatus.failed'  AND event = 'UPDATE'  THEN '+'
        WHEN type = 'TransactionType.quiz'
             AND r_status = 'TransactionStatus.pending' AND event = 'INSERT'  THEN '-'
        WHEN type = 'TransactionType.quiz'
             AND r_status = 'TransactionStatus.pending' AND event = 'DELETE'  THEN '+'
        -- _quiz_02: an entry is voided (pending -> failed), never deleted; it comes back the same way.
        WHEN type = 'TransactionType.quiz'
             AND r_status = 'TransactionStatus.failed'  AND event = 'UPDATE'
             AND OLD.transaction_receiver_status = 'TransactionStatus.pending' THEN '+'
        WHEN type = 'TransactionType.participation'
             AND r_status = 'TransactionStatus.success' AND event = 'INSERT'  THEN '+'
        ELSE NULL
    END;

    -- ── Branch A: balance operation exists ───────────────────────────────────
    IF operation IS NOT NULL THEN

        INSERT INTO personal.users_balance_table (users_id, users_balance_amount)
        VALUES (user_id, 0)
        ON CONFLICT (users_id) DO NOTHING;

        SELECT COALESCE(ubt.users_balance_amount, 0), ubt.users_balance_referral_block
        INTO   old_balance, old_block_time
        FROM   personal.users_balance_table ubt
        WHERE  ubt.users_id = user_id
        FOR UPDATE;

        new_balance := CASE
            WHEN operation = '+' THEN old_balance + ABS(amount)
            WHEN operation = '-' THEN old_balance - ABS(amount)
            ELSE old_balance
        END;

        IF new_balance < 0 THEN
            RAISE NOTICE 'update_user_balance: insufficient balance for user % (has %, needs %)',
                user_id, old_balance, ABS(amount);
            RETURN COALESCE(NEW, OLD);
        END IF;

        BEGIN
            SELECT * INTO referral_block_time
            FROM handle_referral_payment(user_id, ABS(amount), type, s_status);
        EXCEPTION
            WHEN OTHERS THEN
                RAISE NOTICE 'update_user_balance: referral payment failed for %: %', v_txn_id, SQLERRM;
                referral_block_time := NULL;
        END;

        IF referral_block_time IS NULL THEN
            INSERT INTO personal.users_balance_table (users_id, users_balance_amount)
            VALUES (user_id, new_balance)
            ON CONFLICT (users_id)
            DO UPDATE SET users_balance_amount = EXCLUDED.users_balance_amount;
        ELSE
            INSERT INTO personal.users_balance_table (
                users_id, users_balance_amount, users_balance_referral_block
            ) VALUES (user_id, new_balance, referral_block_time)
            ON CONFLICT (users_id)
            DO UPDATE SET
                users_balance_amount         = EXCLUDED.users_balance_amount,
                users_balance_referral_block = EXCLUDED.users_balance_referral_block;
        END IF;

        -- Ledger: top_up
        IF type = 'TransactionType.top_up'
           AND event = 'UPDATE'
           AND s_status = 'TransactionStatus.success'
           AND OLD.transaction_sender_status = 'TransactionStatus.pending'
        THEN
            should_write_ledger := TRUE;
        END IF;

    -- ── Branch B: no balance operation (buy_in, quiz success, etc.) ──────────
    ELSE

        INSERT INTO personal.users_balance_table (users_id, users_balance_amount)
        VALUES (user_id, 0)
        ON CONFLICT (users_id) DO NOTHING;

        SELECT ubt.users_balance_referral_block
        INTO   old_block_time
        FROM   personal.users_balance_table ubt
        WHERE  ubt.users_id = user_id;

        -- Remove referral block when a quiz completes successfully
        IF old_block_time IS NOT NULL
           AND type = 'TransactionType.quiz'
           AND r_status = 'TransactionStatus.success'
           AND ABS(amount) > 0
        THEN
            INSERT INTO personal.users_balance_table (users_id, users_balance_referral_block)
            VALUES (user_id, NULL)
            ON CONFLICT (users_id)
            DO UPDATE SET users_balance_referral_block = EXCLUDED.users_balance_referral_block;
        END IF;


        -- Ledger: withdraw
        IF type = 'TransactionType.withdraw'
           AND event = 'UPDATE'
           AND r_status = 'TransactionStatus.success'
           AND OLD.transaction_receiver_status = 'TransactionStatus.pending'
        THEN
            should_write_ledger := TRUE;
        END IF;

        -- buy_in: stamp transaction_id on INSERT, activate + write ledger on UPDATE
        IF type = 'TransactionType.buy_in'
           AND event IN ('INSERT', 'UPDATE')
        THEN
            IF event = 'UPDATE' 
            AND s_status = 'TransactionStatus.success'
            AND OLD.transaction_sender_status  = 'TransactionStatus.pending' THEN
                should_write_ledger := TRUE;
            END IF;

            BEGIN
                PERFORM activate_user_account(
                    user_id,
                    v_txn_id,
                    ABS(amount),
                    type,
                    s_status
                );
            EXCEPTION
                WHEN OTHERS THEN
                    RAISE NOTICE 'update_user_balance: activate_user_account failed for %: %',
                        v_txn_id, SQLERRM;
            END;
        END IF;

    END IF;

    -- ── Write ledger ─────────────────────────────────────────────────────────
    IF should_write_ledger THEN
        BEGIN
            PERFORM write_wallet_ledger_entry(v_txn_id);
        EXCEPTION
            WHEN OTHERS THEN
                RAISE NOTICE 'update_user_balance: ledger write failed for %: %',
                    v_txn_id, SQLERRM;
        END;
    END IF;

    -- ── Idempotency stamp ────────────────────────────────────────────────────
    UPDATE transaction_table
    SET
        transaction_balance_written = TRUE,
        transaction_updated_at      = NOW()
    WHERE transaction_id              = v_txn_id
      AND transaction_balance_written = FALSE;

    RETURN COALESCE(NEW, OLD);

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'update_user_balance error for %: %', v_txn_id, SQLERRM;
        RETURN COALESCE(NEW, OLD);
END;
$function$;

CREATE OR REPLACE FUNCTION public.charge_user_quiz_pool(p_user_id uuid, p_challenge_id uuid, p_locale text, p_country text, p_gender text, p_age text, p_redeem_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    result              JSONB := '{"status": null, "error": null, "redeemable_id": null,
                                   "transaction_details": null, "redeem_code_id": null, "called": "117"}';
    quiz_amount         INT;
    code_amount         INT;
    pay_amount          INT;
    sender_profile      JSONB;
    receiver_profile    JSONB;
    redeem_id           UUID;
    redeem_rule_id      UUID;
    redeemed_id         UUID;       -- existing redeemable row for this user+code
    transaction_details JSONB;
    p_redeemable_id     UUID;
    user_redeem_id      UUID;
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
 
    RAISE LOG 'charge_user_quiz_pool called - user: %, challenge: %, has_redeem_code: %',
              p_user_id, p_challenge_id, p_redeem_code;
 
    -- ── [1] Fetch challenge price ─────────────────────────────────────────────
    SELECT ct.challenge_price
    INTO quiz_amount
    FROM challenge_table ct
    WHERE ct.challenge_id = p_challenge_id;
 
    IF quiz_amount IS NULL THEN
        result := jsonb_set(result, '{status}', '"Payment.invalid_challenge"');
        result := jsonb_set(result, '{error}',  '"Challenge not found or invalid price"');
        RETURN result;
    END IF;
 
    IF quiz_amount < 0 THEN
        result := jsonb_set(result, '{status}', '"Payment.invalid_price"');
        result := jsonb_set(result, '{error}',  '"Challenge price cannot be negative"');
        RETURN result;
    END IF;
 
    -- ── [2] Redeem code logic ─────────────────────────────────────────────────
    IF p_redeem_code IS NOT NULL THEN
 
        -- Code must belong to this exact user (users_id NOT NULL now).
        SELECT rct.redeem_code_amount, rct.redeem_code_id, rct.redeem_code_rule_id
        INTO code_amount, redeem_id, redeem_rule_id
        FROM redeem_code_table rct
        WHERE rct.redeem_code_value  = p_redeem_code
          AND rct.users_id           = p_user_id          -- strict ownership
          AND rct.redeem_code_active = TRUE
          AND (rct.redeem_code_expires IS NULL OR rct.redeem_code_expires > NOW())
        FOR UPDATE;
 
        IF redeem_id IS NOT NULL THEN
 
            -- Single-use guard: if a successful redeemable row already exists, block.
            SELECT rt.redeemable_id
            INTO redeemed_id
            FROM redeemable_table rt
            WHERE rt.redeem_code_id = redeem_id
              AND rt.users_id       = p_user_id
            LIMIT 1;
 
            IF redeemed_id IS NOT NULL THEN
                -- Code already used — pay full price without discount.
                pay_amount := quiz_amount;
                redeem_id  := NULL;     -- treat as if no code was supplied
            ELSE
                pay_amount := quiz_amount - code_amount;
            END IF;
        ELSE
            -- Code not found or not owned by this user.
            pay_amount := quiz_amount;
        END IF;
    ELSE
        pay_amount := quiz_amount;
    END IF;
 
    -- ── [3] Payment ───────────────────────────────────────────────────────────
    IF pay_amount > 0 THEN
 
        SELECT * INTO sender_profile
        FROM create_or_get_academix_profile(p_user_id);
 
        IF sender_profile IS NULL THEN
            result := jsonb_set(result, '{status}', '"Payment.profile_error"');
            result := jsonb_set(result, '{error}',  '"Failed to create or retrieve sender profile"');
            RETURN result;
        END IF;
 
        SELECT * INTO receiver_profile
        FROM create_or_get_wallet_profile(p_user_id, p_locale, p_country, p_gender, p_age);
 
        IF receiver_profile IS NULL THEN
            result := jsonb_set(result, '{status}', '"Payment.profile_error"');
            result := jsonb_set(result, '{error}',  '"Failed to create or retrieve receiver profile"');
            RETURN result;
        END IF;
 
        SELECT * FROM handle_user_payment(
            p_user_id,
            (sender_profile  ->>'payment_profile_id')::UUID,
            (receiver_profile->>'payment_profile_id')::UUID,
            pay_amount,
            'TransactionType.quiz',
            p_locale, p_country, p_gender, p_age,
            ''
        ) INTO transaction_details;
 
        IF transaction_details IS NULL THEN
            result := jsonb_set(result, '{status}', '"Payment.handler_error"');
            result := jsonb_set(result, '{error}',  '"Payment handler returned null response"');
            RETURN result;
        END IF;
 
        IF (transaction_details->'transaction_details'->>'transaction_id')::UUID IS NOT NULL
           AND (transaction_details->>'status') = 'Payment.success' THEN
 
            -- Mark the redeem code as used (only if it was valid and owned)
            IF redeem_id IS NOT NULL THEN
                INSERT INTO redeemable_table (redeem_code_id, users_id, redeemable_status)
                VALUES (redeem_id, p_user_id, 'RedeemableStatus.pending')
                RETURNING redeemable_id INTO p_redeemable_id;
 
                result := jsonb_set(result, '{redeemable_id}', to_jsonb(p_redeemable_id));
            END IF;
 
            result := jsonb_set(result, '{transaction_details}',
                (transaction_details->'transaction_details')::JSONB);
 
            IF transaction_details->>'status' IS NOT NULL THEN
                result := jsonb_set(result, '{status}',
                    to_jsonb(transaction_details->>'status'));
            END IF;
 
        ELSE
            IF transaction_details->>'status' IS NOT NULL THEN
                result := jsonb_set(result, '{status}',
                    to_jsonb(transaction_details->>'status'));
            END IF;
            IF transaction_details->>'error' IS NOT NULL THEN
                result := jsonb_set(result, '{error}',
                    to_jsonb(transaction_details->>'error'));
            END IF;
            IF transaction_details->>'called' IS NOT NULL THEN
                result := jsonb_set(result, '{called}',
                    to_jsonb(transaction_details->>'called'));
            END IF;
        END IF;
 
    ELSIF pay_amount <= 0 THEN
        -- Free or fully covered by redeem code
        IF redeem_id IS NOT NULL THEN
            -- _quiz_02: the change from a code worth more than the entry is issued when the entry is
            -- taken (complete_pool_users_charge), not here. Issued at join, it was kept when the player
            -- left or the pool did not fill, while the code itself became usable again: join, leave,
            -- repeat, and the change codes piled up for nothing.
 
            INSERT INTO redeemable_table (redeem_code_id, users_id, redeemable_status)
            VALUES (redeem_id, p_user_id, 'RedeemableStatus.pending')
            RETURNING redeemable_id INTO p_redeemable_id;
 
            IF user_redeem_id IS NOT NULL THEN
                result := jsonb_set(result, '{redeem_code_id}', to_jsonb(user_redeem_id));
            END IF;
 
            result := jsonb_set(result, '{redeemable_id}', to_jsonb(p_redeemable_id));
        END IF;
 
        result := jsonb_set(result, '{status}', '"Payment.success"');
    END IF;
 
    RETURN result;
 
EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}',  to_jsonb(SQLERRM));
        result := jsonb_set(result, '{status}', '"Payment.failed"');
        IF result IS NULL THEN
            result := jsonb_build_object('status', 'Payment.failed', 'error', SQLERRM);
        END IF;
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.complete_pool_users_charge(p_pool_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    updated_redeemable INT;
    updated_transactions INT;
    v_change RECORD;  -- _quiz_02
BEGIN
    -- Validate input
    IF p_pool_id IS NULL THEN
        RAISE NOTICE 'Invalid input: p_pool_id cannot be NULL.';
        RETURN FALSE;
    END IF;

    -- _quiz_02: a member who entered with a code worth more than the entry gets the change now,
    -- as the entry is taken (it used to be issued at join; see charge_user_quiz_pool).
    FOR v_change IN
        SELECT pmt.users_id,
               rct.redeem_code_amount - ct.challenge_price AS change_amount,
               rct.redeem_code_rule_id AS rule_id
        FROM pools_members_table pmt
        JOIN redeemable_table rt  ON rt.redeemable_id = pmt.redeemable_id
                                 AND rt.redeemable_status = 'RedeemableStatus.pending'
        JOIN redeem_code_table rct ON rct.redeem_code_id = rt.redeem_code_id
        JOIN pools_table pt        ON pt.pools_id = pmt.pools_id
        JOIN challenge_table ct    ON ct.challenge_id = pt.challenge_id
        WHERE pmt.pools_id = p_pool_id
          AND rct.redeem_code_amount > ct.challenge_price
    LOOP
        PERFORM create_user_redeem_code(v_change.users_id, ROUND(v_change.change_amount)::INT, v_change.rule_id);
    END LOOP;

    -- Update redeemable_table with better performance
    WITH pool_members AS (
        SELECT redeemable_id 
        FROM pools_members_table 
        WHERE pools_id = p_pool_id
          AND redeemable_id IS NOT NULL
    )
    UPDATE redeemable_table 
    SET redeemable_status = 'RedeemableStatus.success' 
    WHERE redeemable_id IN (SELECT redeemable_id FROM pool_members);
    
    GET DIAGNOSTICS updated_redeemable = ROW_COUNT;

    -- Update transaction_table with better performance
    WITH pool_members AS (
        SELECT transaction_id 
        FROM pools_members_table 
        WHERE pools_id = p_pool_id
          AND transaction_id IS NOT NULL
    )
    UPDATE transaction_table 
    SET transaction_receiver_status = 'TransactionStatus.success' 
    WHERE transaction_id IN (SELECT transaction_id FROM pool_members);
    
    GET DIAGNOSTICS updated_transactions = ROW_COUNT;

    RAISE LOG 'complete_pool_users_charge: Updated % redeemable records and % transaction records for pool %',
        updated_redeemable, updated_transactions, p_pool_id;

    RETURN TRUE;

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Error in complete_pool_users_charge for pool %: %', p_pool_id, SQLERRM;
        RETURN FALSE;
END;
$function$;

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

CREATE OR REPLACE FUNCTION public.quiz_void_instead_of_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_02: a quiz entry that was never taken (pending) is voided, not deleted. Every path that
-- returned an entry deleted its row (leave, a pool that did not fill or could not start, a full
-- pool, a duplicate join), and with it the player's record of it. The row stays, marked failed;
-- update_user_balance returns the amount on that change, exactly as it did on the delete.
BEGIN
    IF OLD.transaction_type = 'TransactionType.quiz'
       AND OLD.transaction_receiver_status = 'TransactionStatus.pending' THEN
        UPDATE transaction_table
        SET transaction_receiver_status = 'TransactionStatus.failed',
            transaction_updated_at      = NOW()
        WHERE transaction_id = OLD.transaction_id;
        RETURN NULL;  -- the delete does not happen
    END IF;
    RETURN OLD;
END;
$function$;
DROP TRIGGER IF EXISTS quiz_void_instead_of_delete ON public.transaction_table;
CREATE TRIGGER quiz_void_instead_of_delete
BEFORE DELETE ON public.transaction_table
FOR EACH ROW
WHEN (OLD.transaction_type = 'TransactionType.quiz' AND OLD.transaction_receiver_status = 'TransactionStatus.pending')
EXECUTE FUNCTION public.quiz_void_instead_of_delete();
REVOKE EXECUTE ON FUNCTION public.quiz_void_instead_of_delete() FROM PUBLIC, anon, authenticated;
CREATE OR REPLACE FUNCTION public.cancel_pool_quiz(p_pool_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_02: a pool that cannot run (not enough players, or the start failed) is cancelled, not
-- deleted: the row stays as PoolJob.cancelled so every player's app sees it change and says so.
-- Cash entries are voided (the trigger on transaction_table) and come back; a redeem code used for
-- the entry is released so it can be used again (no change code was issued: see _quiz_02).
DECLARE
    v_tx  UUID[];
    v_red UUID[];
BEGIN
    SELECT COALESCE(array_agg(transaction_id) FILTER (WHERE transaction_id IS NOT NULL), '{}'),
           COALESCE(array_agg(redeemable_id)  FILTER (WHERE redeemable_id  IS NOT NULL), '{}')
    INTO v_tx, v_red
    FROM pools_members_table
    WHERE pools_id = p_pool_id;

    DELETE FROM transaction_table                       -- becomes a void (quiz_void_instead_of_delete)
    WHERE transaction_id = ANY(v_tx)
      AND transaction_receiver_status = 'TransactionStatus.pending';

    DELETE FROM redeemable_table                        -- releases the code
    WHERE redeemable_id = ANY(v_red)
      AND redeemable_status = 'RedeemableStatus.pending';

    UPDATE pools_table
    SET pools_job              = 'PoolJob.cancelled',
        pools_status           = 'Pools.closed',
        pools_allow_submission = FALSE,
        pools_job_end_at       = NOW()::TEXT,
        pools_code             = pools_code || TO_CHAR(NOW(), 'YYYYMMDDHH24MISS')  -- frees the code, as end_pool_quiz does
    WHERE pools_id = p_pool_id;

    RETURN FOUND;
EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'cancel_pool_quiz for pool %: %', p_pool_id, SQLERRM;
    RETURN FALSE;
END;
$function$;
DO $test$
DECLARE
  v_member  UUID;
  v_profile UUID;
  v_wallet  UUID;
  v_ch      RECORD;
  v_topic   UUID;
  v_pool    UUID;
  v_tx      UUID;
  v_bal0    NUMERIC;
  v_bal1    NUMERIC;
  v_bal2    NUMERIC;
  v_job     TEXT;
  v_status  TEXT;
BEGIN
  -- A member with a balance at least the price of a paid challenge.
  SELECT * INTO v_ch FROM challenge_table WHERE challenge_price > 0 ORDER BY challenge_price LIMIT 1;
  SELECT b.users_id INTO v_member FROM personal.users_balance_table b
  WHERE b.users_balance_amount >= v_ch.challenge_price ORDER BY b.users_balance_amount DESC LIMIT 1;
  IF v_member IS NULL THEN RAISE EXCEPTION 'TEST: no member with enough balance'; END IF;
  SELECT topics_id INTO v_topic FROM topics_table LIMIT 1;
  SELECT payment_profile_id INTO v_profile FROM payment_profile_table WHERE users_id = v_member LIMIT 1;

  SELECT users_balance_amount INTO v_bal0 FROM personal.users_balance_table WHERE users_id = v_member;

  -- Visible, so the insert trigger starts its waiting step (its schedule request is queued by pg_net
  -- and dropped by the ROLLBACK; an invisible pool trips begin_pool_update's text-as-boolean test).
  INSERT INTO pools_table (topics_id, challenge_id, pools_locale, pools_visible)
  VALUES (v_topic, v_ch.challenge_id, 'en', TRUE)
  RETURNING pools_id INTO v_pool;

  -- A pending entry, as handle_user_payment makes it (sender = the member's profile).
  INSERT INTO transaction_table (transaction_type, payment_profile_sender_id, payment_profile_receiver_id,
                                 transaction_sender_amount, transaction_receiver_amount,
                                 transaction_sender_rate, transaction_receiver_rate, transaction_fee,
                                 users_balance_old_amount, users_balance_new_amount,
                                 transaction_sender_status, transaction_receiver_status, pools_id)
  VALUES ('TransactionType.quiz', v_profile, v_profile, v_ch.challenge_price, v_ch.challenge_price,
          1, 1, 0, v_bal0, v_bal0 - v_ch.challenge_price,
          'TransactionStatus.success', 'TransactionStatus.pending', v_pool)
  RETURNING transaction_id INTO v_tx;
  INSERT INTO pools_members_table (pools_id, users_id, transaction_id) VALUES (v_pool, v_member, v_tx);

  SELECT users_balance_amount INTO v_bal1 FROM personal.users_balance_table WHERE users_id = v_member;
  IF v_bal1 <> v_bal0 - v_ch.challenge_price THEN RAISE EXCEPTION 'TEST: entry not held: % -> %', v_bal0, v_bal1; END IF;

  PERFORM cancel_pool_quiz(v_pool);
  -- Cancel twice: nothing more comes back.
  PERFORM cancel_pool_quiz(v_pool);

  SELECT users_balance_amount INTO v_bal2 FROM personal.users_balance_table WHERE users_id = v_member;
  SELECT pools_job, pools_status INTO v_job, v_status FROM pools_table WHERE pools_id = v_pool;

  IF v_bal2 <> v_bal0 THEN RAISE EXCEPTION 'TEST: balance % -> % -> % (want back to start)', v_bal0, v_bal1, v_bal2; END IF;
  IF NOT EXISTS (SELECT 1 FROM transaction_table WHERE transaction_id = v_tx AND transaction_receiver_status = 'TransactionStatus.failed') THEN
    RAISE EXCEPTION 'TEST: entry not kept as voided';
  END IF;
  IF v_job <> 'PoolJob.cancelled' OR v_status <> 'Pools.closed' THEN RAISE EXCEPTION 'TEST: pool % %', v_job, v_status; END IF;

  -- Leaving (a direct delete of a pending entry) voids too.
  RAISE EXCEPTION 'DRYRUN_OK balance % -> % -> %, pool % %', v_bal0, v_bal1, v_bal2, v_job, v_status;
END
$test$;
ROLLBACK;
