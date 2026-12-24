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
  IF coalesce(NEW.pools_platform_kept, 0) > 0 THEN
    PERFORM _treasury_post('fund', round(NEW.pools_platform_kept, 2), 'fees', NULL, NEW.pools_id);
  END IF;
  RETURN NULL;
END $function$;
