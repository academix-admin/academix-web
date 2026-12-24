-- schema:   public
-- function: _credit_seat_refund(p_tx uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_seat_refund(p_tx uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE s credit_seat_table;
BEGIN
  UPDATE credit_seat_table SET refunded_at = now()
   WHERE transaction_id = p_tx AND settled_at IS NULL AND refunded_at IS NULL RETURNING * INTO s;
  IF FOUND AND s.locked_part > 0 THEN
    PERFORM public._credit_lock_move(s.users_id, s.locked_part, 'refund', p_tx, NULL, 'entry returned');
  END IF;
END $function$;
