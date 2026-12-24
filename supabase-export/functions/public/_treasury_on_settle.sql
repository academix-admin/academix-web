-- schema:   public
-- function: _treasury_on_settle()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_on_settle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_share numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'treasury_fee_share')::numeric, 0);
BEGIN
  IF coalesce(NEW.pools_platform_kept, 0) > 0 AND v_share > 0 THEN
    PERFORM _treasury_post('fund', round(NEW.pools_platform_kept * v_share, 2), 'fees', NULL, NEW.pools_id);
    PERFORM _treasury_release_waiting();
  END IF;
  RETURN NULL;
END $function$;
