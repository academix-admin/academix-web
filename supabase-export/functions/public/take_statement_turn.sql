-- schema:   public
-- function: take_statement_turn(p_user_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.take_statement_turn(p_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
BEGIN
  -- One at a time for one person, so many asked at once are still counted.
  PERFORM pg_advisory_xact_lock(hashtextextended('statement:' || p_user_id, 0));
  DELETE FROM statement_turn_table WHERE users_id = p_user_id AND asked_at < now() - interval '1 day';
  IF (SELECT count(*) >= 20 OR count(*) FILTER (WHERE asked_at > now() - interval '1 hour') >= 5 FROM statement_turn_table WHERE users_id = p_user_id) THEN RETURN false; END IF;
  INSERT INTO statement_turn_table (users_id) VALUES (p_user_id);
  RETURN true;
END $function$

