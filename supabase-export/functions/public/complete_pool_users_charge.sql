-- schema:   public
-- function: complete_pool_users_charge(p_pool_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
$function$

