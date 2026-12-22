-- schema:   public
-- function: cancel_pool_quiz(p_pool_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
$function$

