-- schema:   public
-- function: _sign_in_turn(p_kind text, p_check text, p_each integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._sign_in_turn(p_kind text, p_check text, p_each integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_who text := md5(p_kind || ':' || lower(coalesce(p_check, '')));
  v_place text := md5(p_kind || ':' || coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip', '-'));
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('sign_in:' || v_who));   -- one at a time for an account, so a burst cannot slip past the count
  DELETE FROM sign_in_try_table WHERE who = v_who AND at < now() - interval '1 day';
  IF (SELECT count(*) FROM sign_in_try_table WHERE who = v_who AND place = v_place AND at > now() - interval '15 minutes') >= p_each
     OR (SELECT count(*) FROM sign_in_try_table WHERE who = v_who AND at > now() - interval '1 hour') >= 60
     OR (SELECT count(*) FROM sign_in_try_table WHERE place = v_place AND at > now() - interval '1 hour') >= 600 THEN RETURN false; END IF;
  INSERT INTO sign_in_try_table (who, place) VALUES (v_who, v_place);
  RETURN true;
END $function$

