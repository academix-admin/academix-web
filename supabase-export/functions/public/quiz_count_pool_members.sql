-- schema:   public
-- function: quiz_count_pool_members()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.quiz_count_pool_members()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _quiz_03: keeps pools_table.pools_members_count true on every join and leave.
DECLARE
    v_pool UUID := COALESCE(NEW.pools_id, OLD.pools_id);
BEGIN
    UPDATE pools_table
    SET pools_members_count = (SELECT count(*) FROM pools_members_table WHERE pools_id = v_pool)
    WHERE pools_id = v_pool;
    RETURN NULL;
END;
$function$

