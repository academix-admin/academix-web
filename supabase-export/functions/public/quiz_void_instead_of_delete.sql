-- schema:   public
-- function: quiz_void_instead_of_delete()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
