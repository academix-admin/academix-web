-- schema:   public
-- function: _seat_shared(p_pool uuid, p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._seat_shared(p_pool uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM seat_device_table me
    JOIN seat_device_table other ON other.pools_id = me.pools_id AND other.users_id <> me.users_id
    WHERE me.pools_id = p_pool AND me.users_id = p_user
      AND me.ip IS NOT NULL AND me.ip = other.ip
      AND me.user_agent IS NOT NULL AND me.user_agent = other.user_agent
      AND (me.device_name IS NULL OR other.device_name IS NULL OR me.device_name = other.device_name))
$function$

