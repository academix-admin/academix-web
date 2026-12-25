-- schema:   public
-- function: _share_group_code()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_group_code()
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
-- _hosts_01: an 8-letter join code that no group uses yet (the shared quiz's alphabet).
DECLARE v_alphabet constant text := 'abcdefghjkmnpqrstuvwxyz23456789'; v_code text;
BEGIN
  LOOP
    SELECT string_agg(substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1), '') INTO v_code FROM generate_series(1, 8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.share_group_table WHERE share_group_code = v_code);
  END LOOP;
  RETURN v_code;
END;
$function$

