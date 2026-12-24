-- schema:   public
-- function: _gift_expire()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._gift_expire()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE g uuid; n int := 0;
BEGIN
  FOR g IN SELECT gift_id FROM gift_code_table WHERE status = 'live' AND expires_at <= now() LOOP
    BEGIN PERFORM public._gift_close(g); n := n + 1;
    EXCEPTION WHEN OTHERS THEN RAISE WARNING '_gift_expire %: %', g, SQLERRM; END;
  END LOOP;
  RETURN n;
END $function$;
