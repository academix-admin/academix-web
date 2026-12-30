-- schema:   public
-- function: _reel_key(p_name text, p_value text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._reel_key(p_name text, p_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v uuid := (SELECT id FROM vault.secrets WHERE name = p_name LIMIT 1);
BEGIN
  IF v IS NULL THEN PERFORM vault.create_secret(p_value, p_name, 'Set by _reels_01'); ELSE PERFORM vault.update_secret(v, p_value); END IF;
END $function$

