-- schema:   public
-- function: _treasury_on_settle()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_on_settle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM _treasury_fill(NEW.pools_platform_kept, 'fees', NEW.pools_id);
  RETURN NULL;
END $function$

