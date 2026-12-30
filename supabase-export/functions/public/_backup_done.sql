-- schema:   public
-- function: _backup_done(p_bytes bigint, p_rows bigint)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._backup_done(p_bytes bigint, p_rows bigint)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  INSERT INTO backup_run_table (bytes, row_count) VALUES (p_bytes, p_rows) $function$

