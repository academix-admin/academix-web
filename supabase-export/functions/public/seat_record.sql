-- schema:   public
-- function: seat_record(p_user uuid, p_pool uuid, p_session uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.seat_record(p_user uuid, p_pool uuid, p_session uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'extensions'
AS $function$
BEGIN
  INSERT INTO public.seat_device_table (pools_id, users_id, session_id, ip, user_agent, device_name, platform)
  SELECT p_pool, p_user, p_session, host(s.ip)::text, s.user_agent, d.device_name, d.platform
  FROM (SELECT 1) one
  LEFT JOIN auth.sessions s ON s.id = p_session
  LEFT JOIN public.session_devices d ON d.session_id = p_session
  ON CONFLICT (pools_id, users_id) DO NOTHING;
  RETURN public._seat_shared(p_pool, p_user);
END;
$function$;
