-- schema:   public
-- function: integrity_release_overdue()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.integrity_release_overdue()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE r record; n int := 0;
BEGIN
  FOR r IN SELECT prize_hold_id FROM prize_hold_table WHERE hold_status = 'held' AND created_at < now() - INTERVAL '72 hours' ORDER BY created_at LOOP
    IF public._integrity_pay(r.prize_hold_id, NULL, true, 'released after 72 hours without a decision') THEN n := n + 1; END IF;
  END LOOP;
  RETURN n;
END;
$function$

