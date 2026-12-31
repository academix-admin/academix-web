-- schema:   public
-- function: cancel_pool_quiz(p_pool_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
$function$

