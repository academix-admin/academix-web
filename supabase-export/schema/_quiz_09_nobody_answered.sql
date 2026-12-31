-- _quiz_09: nobody answered, so nobody won. When a game ends and no player picked a single answer, every entry comes
-- back (coins and play credit alike), nobody is paid, and the players are told. Before, whoever joined first took the prize.
-- Also: a question that ran out of time no longer counts as "answered something" for a tie or for points, and a player
-- who entered on play credit is now told when a game is called off.
BEGIN;
CREATE OR REPLACE FUNCTION public._player_answered(p_pool uuid, p_user uuid DEFAULT NULL)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- Somebody (or this player) picked at least one answer. A question left to run out has a row but no pick.
  SELECT EXISTS (SELECT 1 FROM pools_question_table q
                   JOIN question_tracker_table t ON t.pools_question_id = q.pools_question_id
                   JOIN option_tracker_table o ON o.question_tracker_id = t.question_tracker_id
                  WHERE q.pools_id = p_pool AND (p_user IS NULL OR t.users_id = p_user))
$function$;
REVOKE ALL ON FUNCTION public._player_answered(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._player_answered(uuid, uuid) TO service_role;
-- Each answer sent, and the rule above, look picks up by their question: without this they read the whole table.
CREATE INDEX IF NOT EXISTS option_tracker_by_question ON public.option_tracker_table (question_tracker_id);
ALTER TABLE public.credit_treasury_ledger_table DROP CONSTRAINT credit_treasury_ledger_table_kind_check;
ALTER TABLE public.credit_treasury_ledger_table ADD CONSTRAINT credit_treasury_ledger_table_kind_check CHECK (kind IN ('fund', 'mint', 'spend', 'expire', 'void', 'return'));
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
        WHEN type = 'TransactionType.withdraw' THEN  -- _pay_05: the coins sent and the fee, out and back alike
            CASE WHEN event = 'DELETE' THEN ABS(OLD.transaction_sender_amount) + OLD.transaction_fee
                 ELSE ABS(NEW.transaction_sender_amount) + NEW.transaction_fee
            END
        WHEN type = 'TransactionType.quiz' THEN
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
             -- _quiz_09: an entry already taken comes back too, when nobody answered.
             AND OLD.transaction_receiver_status IN ('TransactionStatus.pending', 'TransactionStatus.success') THEN '+'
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

CREATE OR REPLACE FUNCTION public._treasury_post(p_kind text, p_amount numeric, p_source text DEFAULT NULL::text, p_code uuid DEFAULT NULL::uuid, p_pool uuid DEFAULT NULL::uuid, p_user uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_pot text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE t credit_treasury_table;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN; END IF;
  INSERT INTO credit_treasury_table (currency) VALUES ('ADC') ON CONFLICT (currency) DO NOTHING;
  SELECT * INTO t FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
  CASE p_kind
    WHEN 'fund'   THEN t.available := t.available + p_amount;
    WHEN 'mint'   THEN t.available := t.available - p_amount; t.outstanding := t.outstanding + p_amount;
    WHEN 'spend'  THEN t.outstanding := t.outstanding - p_amount;
    WHEN 'return' THEN t.outstanding := t.outstanding + p_amount;  -- _quiz_09: a spend undone, the credit is owed again
    WHEN 'expire' THEN t.outstanding := t.outstanding - p_amount; t.available := t.available + p_amount;
    WHEN 'void'   THEN t.outstanding := t.outstanding - p_amount;
  END CASE;
  UPDATE credit_treasury_table SET available = t.available, outstanding = GREATEST(t.outstanding, 0), updated_at = now() WHERE currency = 'ADC';
  IF p_pot IS NOT NULL AND p_kind IN ('fund', 'mint', 'expire') THEN
    INSERT INTO credit_pot_table (pot) VALUES (p_pot) ON CONFLICT (pot) DO NOTHING;
    UPDATE credit_pot_table
       SET balance = balance + CASE WHEN p_kind = 'mint' THEN -p_amount ELSE p_amount END,
           funded_total = funded_total + CASE WHEN p_kind = 'fund' THEN p_amount ELSE 0 END,
           given_total = given_total + CASE WHEN p_kind = 'mint' THEN p_amount WHEN p_kind = 'expire' THEN -p_amount ELSE 0 END,
           updated_at = now()
     WHERE pot = p_pot;
  END IF;
  INSERT INTO credit_treasury_ledger_table (kind, source, amount, redeem_code_id, pools_id, users_id, note, available_after, outstanding_after, pot)
  VALUES (p_kind, p_source, p_amount, p_code, p_pool, p_user, p_note, t.available, GREATEST(t.outstanding, 0), p_pot);
END $function$;

CREATE OR REPLACE FUNCTION public.cancel_pool_quiz(p_pool_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_02: a pool that cannot run is cancelled, not deleted: the row stays as PoolJob.cancelled so
-- every player's app sees it change and says so.
-- _quiz_09: the one way every entry comes back, held (before the start) or already taken (nobody
-- answered). Coins: the entry is marked failed and update_user_balance returns it. Play credit: its
-- spend is undone in the credit books and the credit is free again. Never after prizes are set.
DECLARE
    v_pool  pools_table;
    v_price NUMERIC;
    v_tx    UUID[];
    v_red   UUID[];
    s       RECORD;
BEGIN
    SELECT * INTO v_pool FROM pools_table WHERE pools_id = p_pool_id FOR UPDATE;
    IF NOT FOUND OR v_pool.pools_job = 'PoolJob.cancelled' OR v_pool.pools_rewarded_at IS NOT NULL OR v_pool.pools_completed_at IS NOT NULL THEN
        RETURN FALSE;
    END IF;
    SELECT challenge_price INTO v_price FROM challenge_table WHERE challenge_id = v_pool.challenge_id;

    SELECT COALESCE(array_agg(transaction_id) FILTER (WHERE transaction_id IS NOT NULL), '{}'),
           COALESCE(array_agg(redeemable_id)  FILTER (WHERE redeemable_id  IS NOT NULL), '{}')
    INTO v_tx, v_red
    FROM pools_members_table
    WHERE pools_id = p_pool_id;

    UPDATE transaction_table
    SET transaction_receiver_status = 'TransactionStatus.failed', transaction_updated_at = NOW()
    WHERE transaction_id = ANY(v_tx)
      AND transaction_type = 'TransactionType.quiz'
      AND transaction_receiver_status IN ('TransactionStatus.pending', 'TransactionStatus.success');

    -- A code worth more than the entry gave its change when the entry was taken: only the entry's part comes back.
    UPDATE redeem_code_table c SET redeem_code_amount = v_price::bigint
    FROM redeemable_table r
    WHERE r.redeemable_id = ANY(v_red) AND r.redeemable_status = 'RedeemableStatus.success'
      AND c.redeem_code_id = r.redeem_code_id AND c.redeem_code_amount > v_price;
    FOR s IN SELECT l.source, l.amount, l.redeem_code_id, l.users_id FROM credit_treasury_ledger_table l
             WHERE l.pools_id = p_pool_id AND l.kind = 'spend' LOOP
        PERFORM _treasury_post('return', s.amount, s.source, s.redeem_code_id, p_pool_id, s.users_id, 'nobody answered');
    END LOOP;

    -- The seat stays without its code: deleting the code's use took the seat with it, and the player was never told.
    UPDATE pools_members_table SET redeemable_id = NULL WHERE pools_id = p_pool_id AND redeemable_id IS NOT NULL;
    DELETE FROM redeemable_table WHERE redeemable_id = ANY(v_red);   -- releases the credit (play_credit_release)

    UPDATE pools_table
    SET pools_job              = 'PoolJob.cancelled',
        pools_status           = 'Pools.closed',
        pools_allow_submission = FALSE,
        pools_job_end_at       = NOW()::TEXT,
        pools_code             = pools_code || TO_CHAR(NOW(), 'YYYYMMDDHH24MISS')  -- frees the code, as end_pool_quiz does
    WHERE pools_id = p_pool_id;

    RETURN TRUE;
EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'cancel_pool_quiz for pool %: %', p_pool_id, SQLERRM;
    RETURN FALSE;
END;
$function$;

CREATE OR REPLACE FUNCTION public.record_pool(p_pools_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  config       JSONB;
  supabase_url TEXT;
  admin_jwt TEXT;
  v_pool pools_table;
BEGIN
  -- _quiz_09: nobody picked a single answer, so nobody won: every entry comes back and nobody is paid.
  -- (It used to go to whoever joined first.) A cancelled game is never graded or paid afterwards.
  SELECT * INTO v_pool FROM pools_table WHERE pools_id = p_pools_id FOR UPDATE;
  IF v_pool.pools_job = 'PoolJob.cancelled' THEN RETURN; END IF;
  IF v_pool.pools_status = 'Pools.active' AND v_pool.pools_graded_at IS NULL AND NOT _player_answered(p_pools_id) THEN
    IF NOT cancel_pool_quiz(p_pools_id) THEN RAISE EXCEPTION 'entries could not be returned'; END IF;
    RETURN;
  END IF;

  -- ── Load supabase_url from config ─────────────────────────────────────────
  -- admin_jwt is passed in from update_pool_status which already loaded config,
  -- but supabase_url is needed here for the async_rpc call so we load it once.
  config       := get_platform_config();
  supabase_url := config->>'supabase_url';
  admin_jwt    := config->>'admin_jwt';
  
  -- ── Settlement chain — sequential, each guards against double-execution ───
  PERFORM end_pool_quiz(p_pools_id);
  PERFORM grade_pool_quiz(p_pools_id);
  PERFORM rank_pool_quiz(p_pools_id);
  PERFORM reward_pool_quiz(p_pools_id);
  PERFORM complete_pool_quiz(p_pools_id);
  PERFORM pay_pool_quiz(p_pools_id);
  PERFORM settle_pool_quiz(p_pools_id);

  -- ── Gamify — async, runs after settlement is fully committed ──────────────
  -- Placed last so it never blocks or rolls back the financial settlement chain.
  -- Uses async_rpc so gamification failures do not affect pool financials.
  PERFORM async_rpc(
    'gamify_pool_quiz',
    jsonb_build_object(
      'p_pool_id',  p_pools_id,
      'jwt_token',  admin_jwt
    ),
    supabase_url,
    admin_jwt
  );

EXCEPTION
  WHEN OTHERS THEN
    RAISE WARNING 'Error in record_pool for pool %: %', p_pools_id, SQLERRM;
    RAISE;  -- re-raise so update_pool_status exception handler also sees it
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
                    -- _quiz_09: a question that ran out of time is not an answer.
                    (NOT _player_answered(p_pool_id, pools_members_table.users_id)) ASC,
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

CREATE OR REPLACE FUNCTION public.reward_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  pool_data           RECORD;
  members_size        INT;
  quiz_price          NUMERIC;
  top_price           NUMERIC;
  mid_price           NUMERIC;
  bot_price           NUMERIC;
  dev_charge_rate     NUMERIC;
  quiz_points         INT;
  mode_checker        TEXT;
  min_size            INT;

  v_part              NUMERIC;  -- _prizes_01: the top places' percent of the prize money; null: the prizes as they were
  dev_charge_list     JSONB := '{"6": 2.38, "7": 4.76, "8": 9.52, "9": 14.28}';

  dev_charge          NUMERIC;
  total_pool          NUMERIC;
  remaining_after_dev NUMERIC;
  total_paid          NUMERIC;
  remaining_for_rank  NUMERIC;
  rank_weight_total   NUMERIC;

  winners_size        INT;
  each_category       INT;
  top_start           INT;
  top_end             INT;
  mid_start           INT;
  mid_end             INT;
  bot_start           INT;
  bot_end             INT;
BEGIN

  -- ── [1] Lock pool row ─────────────────────────────────────────────────────
  SELECT * INTO pool_data
  FROM pools_table
  WHERE pools_id = p_pool_id
  FOR UPDATE;

  IF NOT FOUND THEN RETURN; END IF;

  -- ── [2] Guard: must be ranked and not yet rewarded ────────────────────────
  IF pool_data.pools_ranked_at IS NULL OR pool_data.pools_rewarded_at IS NOT NULL THEN
    RETURN;
  END IF;

  -- ── [3] Load challenge parameters ─────────────────────────────────────────
  SELECT
    ct.challenge_min_participants,
    ct.challenge_price,
    ct.challenge_top_share,
    ct.challenge_mid_share,
    ct.challenge_bot_share,
    ct.challenge_development_charge,
    ct.challenge_points,
    gmt.game_mode_checker,
    CASE WHEN pool_data.pools_created_at::timestamptz >= ct.challenge_prizes_from THEN ct.challenge_ladder END
  INTO
    min_size, quiz_price, top_price, mid_price, bot_price,
    dev_charge_rate, quiz_points, mode_checker, v_part
  FROM challenge_table ct
  LEFT JOIN game_mode_table gmt ON gmt.game_mode_id = ct.game_mode_id
  WHERE ct.challenge_id = pool_data.challenge_id;

  -- ── [4] Count members ─────────────────────────────────────────────────────
  SELECT COUNT(*) INTO members_size
  FROM pools_members_table
  WHERE pools_id = p_pool_id;

  IF members_size = 0 THEN RETURN; END IF;

  -- ── [5] Multiplayer ───────────────────────────────────────────────────────
  IF mode_checker <> 'GameMode.1v1' THEN
    -- _prizes_01: a small game keeps less, rising evenly, so one more player never makes the prizes smaller.
    IF v_part IS NOT NULL THEN dev_charge_list := '{"6": 10, "7": 13, "8": 16, "9": 18}'; END IF;

    -- ── [5a] Pool financials ─────────────────────────────────────────────────
    --
    --    dev_charge is ring-fenced for the platform and pay_pool_quiz.
    --    Players only ever receive from remaining_after_dev.
    --    Tiered dev charge for 6–9, flat rate for 10+.
    total_pool := members_size * quiz_price;

    dev_charge := total_pool * (
      COALESCE(
        (dev_charge_list->>(members_size::TEXT))::NUMERIC,
        dev_charge_rate
      ) / 100
    );

    remaining_after_dev := total_pool - dev_charge;

    -- ── [5b] Winner category boundaries ──────────────────────────────────────
    --
    --    winners_size scales with pool: at least 3, at most members_size.
    --    Each category gets ~1/3. Remainder adjustment ensures exact sum.
    winners_size := GREATEST(3, LEAST(
      CEIL((3.0 * members_size) / GREATEST(min_size, 10))::INT,
      members_size
    ));

    each_category := CEIL(winners_size / 3.0)::INT;

    top_end := each_category;
    mid_end := each_category * 2;
    bot_end := winners_size;

    CASE winners_size % 3
      WHEN 1 THEN top_end := top_end - 1; mid_end := mid_end - 1;
      WHEN 2 THEN top_end := top_end - 1;
      ELSE NULL;
    END CASE;

    top_start := 1;
    mid_start := top_end + 1;
    bot_start := mid_end + 1;

    -- ── [5c] Assign winner prizes and points ──────────────────────────────────
    UPDATE pools_members_table pmt
    SET
      pools_members_category = CASE
        WHEN pmt.pools_members_rank BETWEEN top_start AND top_end THEN 'Position.top'
        WHEN pmt.pools_members_rank BETWEEN mid_start AND mid_end THEN 'Position.mid'
        WHEN pmt.pools_members_rank BETWEEN bot_start AND bot_end THEN 'Position.bot'
      END,
      pools_members_price = CASE
        WHEN pmt.pools_members_rank BETWEEN top_start AND top_end THEN top_price
        WHEN pmt.pools_members_rank BETWEEN mid_start AND mid_end THEN mid_price
        WHEN pmt.pools_members_rank BETWEEN bot_start AND bot_end THEN bot_price
      END,
      pools_members_points = CASE WHEN _player_answered(p_pool_id, pmt.users_id)
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - (pmt.pools_members_rank - 1))::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id
      AND pmt.pools_members_rank BETWEEN top_start AND bot_end;

    -- ── [5d] Remaining after winner prizes ────────────────────────────────────
    SELECT COALESCE(SUM(pools_members_price), 0) INTO total_paid
    FROM pools_members_table
    WHERE pools_id = p_pool_id
      AND pools_members_rank BETWEEN top_start AND bot_end;

    remaining_for_rank := GREATEST(remaining_after_dev - total_paid, 0);

    -- ── [5e] Rank weight total ────────────────────────────────────────────────
    --
    --    Weight = members_size − rank + 1.
    --    Higher-ranked members receive a proportionally larger share.
    SELECT COALESCE(SUM(members_size - pools_members_rank + 1), 0)
    INTO rank_weight_total
    FROM pools_members_table
    WHERE pools_id = p_pool_id
      AND pools_members_rank > bot_end;

    -- ── [5f] Assign rank prizes and points ────────────────────────────────────
    --
    --    Each rank member's prize = their weight / total_weight × remaining_for_rank.
    --    Σ(weight/total_weight) = 1 so total rank prizes = remaining_for_rank exactly.
    UPDATE pools_members_table pmt
    SET
      pools_members_category = 'Position.rank',
      pools_members_price    = CASE
        WHEN rank_weight_total > 0
        THEN GREATEST(0,
          (remaining_for_rank * (members_size - pmt.pools_members_rank + 1))
          / rank_weight_total
        )
        ELSE 0
      END,
      pools_members_points = CASE WHEN _player_answered(p_pool_id, pmt.users_id)
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - pmt.pools_members_rank + 1)::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id
      AND pmt.pools_members_rank > bot_end;

    -- ── [5g] _prizes_01: the ladder. Every place wins more than the one under it, and the first grows with every player. ──
    IF v_part IS NOT NULL THEN
      UPDATE pools_members_table pmt
      SET pools_members_price = l.amount
      FROM public._prize_ladder(members_size, quiz_price, v_part, dev_charge * 100 / total_pool) l
      WHERE pmt.pools_id = p_pool_id AND pmt.pools_members_rank = l.place;
    END IF;

  -- ── [6] 1v1 ───────────────────────────────────────────────────────────────
  --
  --    The remainder after top + mid IS the dev_charge — goes entirely to
  --    platform / pay_pool_quiz contributors. Players receive exactly
  --    top_price (winner) and mid_price (loser). No rank members in 1v1.
  ELSE

    total_pool := quiz_price * 2;
    dev_charge := total_pool - (top_price + mid_price);

    UPDATE pools_members_table pmt
    SET
      pools_members_category = CASE
        WHEN pmt.pools_members_rank = 1 THEN 'Position.top'
        ELSE                                 'Position.mid'
      END,
      pools_members_price = CASE
        WHEN pmt.pools_members_rank = 1 THEN top_price
        ELSE                                 mid_price
      END,
      pools_members_points = CASE WHEN _player_answered(p_pool_id, pmt.users_id)
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - (pmt.pools_members_rank - 1))::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id;

  END IF;

  -- ── [7] Mark pool as rewarded + record pool financials ────────────────────
  --
  --    pools_total_amount and pools_dev_charge are set here because
  --    reward_pool_quiz is the only function that computes these values.
  --    complete_pool_quiz and pay_pool_quiz read them later to compute
  --    pools_platform_kept.
  UPDATE pools_table
  SET
    pools_rewarded_at  = clock_timestamp(),
    pools_total_amount = total_pool,
    pools_dev_charge   = dev_charge
  WHERE pools_id = p_pool_id;

END;
$function$;

CREATE OR REPLACE FUNCTION public._notify_on_game()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_done boolean := OLD.pools_completed_at IS NULL AND NEW.pools_completed_at IS NOT NULL;
        v_off  boolean := NEW.pools_job = 'PoolJob.cancelled' AND OLD.pools_job IS DISTINCT FROM NEW.pools_job;
BEGIN
  IF NOT (v_done OR v_off) THEN RETURN NULL; END IF;
  INSERT INTO notification_table (users_id, kind, once_key, facts)
  SELECT m.users_id, CASE WHEN v_done THEN 'game_result' ELSE 'game_cancelled' END, 'game:' || NEW.pools_id,
         jsonb_build_object('pools_id', NEW.pools_id, 'topics_id', NEW.topics_id, 'topic', t.topics_identity)
         || CASE WHEN v_done THEN jsonb_build_object('rank', m.pools_members_rank, 'won', m.pools_members_price) ELSE jsonb_build_object('entry', c.challenge_price) || CASE WHEN OLD.pools_job = 'PoolJob.pool_period' THEN '{"why": "nobody"}' ELSE '{}' END::jsonb END
    FROM pools_members_table m
    JOIN topics_table t ON t.topics_id = NEW.topics_id
    JOIN challenge_table c ON c.challenge_id = NEW.challenge_id
   WHERE m.pools_id = NEW.pools_id
  ON CONFLICT (users_id, once_key) DO NOTHING;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_game %: %', NEW.pools_id, SQLERRM; RETURN NULL;
END $function$;

CREATE OR REPLACE FUNCTION public.pairing_scan()
 RETURNS integer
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
    UNION ALL
    -- _quiz_09: duels where somebody was shown questions and nobody answered: free looks, so staff see the pair.
    SELECT p.pools_id, min(m.users_id::text)::uuid, max(m.users_id::text)::uuid, NULL
    FROM pools_table p
    JOIN challenge_table ct ON ct.challenge_id = p.challenge_id
    JOIN game_mode_table gm ON gm.game_mode_id = ct.game_mode_id AND gm.game_mode_checker = 'GameMode.1v1'
    JOIN pools_members_table m ON m.pools_id = p.pools_id
    WHERE p.pools_job = 'PoolJob.cancelled' AND p.pools_job_end_at::timestamptz > now() - INTERVAL '7 days'
      AND EXISTS (SELECT 1 FROM pools_question_table q JOIN pools_question_serve_table s USING (pools_question_id) WHERE q.pools_id = p.pools_id)
    GROUP BY p.pools_id HAVING count(*) = 2
  ), pairs AS (
    SELECT a, b, count(*) AS games, count(*) FILTER (WHERE winner = a) AS a_wins, count(*) FILTER (WHERE winner = b) AS b_wins,
           count(*) FILTER (WHERE winner IS NULL) AS returned
    FROM duels GROUP BY a, b
  )
  INSERT INTO pairing_flag_table (user_a, user_b, window_end, games, a_wins, b_wins)
  SELECT a, b, CURRENT_DATE, games, a_wins, b_wins FROM pairs
  WHERE returned >= 3 OR games - returned >= 3 AND GREATEST(a_wins, b_wins) >= 0.8 * (games - returned)
  ON CONFLICT (user_a, user_b, window_end) DO UPDATE SET games = EXCLUDED.games, a_wins = EXCLUDED.a_wins, b_wins = EXCLUDED.b_wins;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END;
$function$;
-- The help answer about the winner says it too.
UPDATE public.help_article_table SET body = jsonb_build_object('en', body ->> 'en' || E'\nIf nobody picks a single answer, nobody wins and every entry comes back.', 'fr', body ->> 'fr' || E'\nSi personne ne choisit une seule réponse, personne ne gagne et chaque entrée est rendue.')
 WHERE slug = 'how-ranked' AND body ->> 'en' NOT LIKE '%nobody wins%';
COMMIT;
