-- schema:   public
-- function: tell_us_sorted(p_tell uuid, p_stars integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.tell_us_sorted(p_tell uuid, p_stars integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v tell_us_table;
BEGIN
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell AND users_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF p_stars IS NULL THEN UPDATE tell_us_table SET state = 'done' WHERE tell_id = p_tell;
  ELSIF v.state <> 'done' OR p_stars NOT BETWEEN 1 AND 5 THEN RETURN '{"status": "Tell.bad"}';
  ELSE UPDATE tell_us_table SET stars = p_stars WHERE tell_id = p_tell; END IF;
  PERFORM _help_nudge((SELECT topic FROM help_key_table));
  RETURN '{"status": "Tell.ok"}';
END $function$

