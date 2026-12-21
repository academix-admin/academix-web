-- schema:   public
-- function: get_my_sessions()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.get_my_sessions()
 RETURNS TABLE(id uuid, user_agent text, ip text, created_at timestamp with time zone, refreshed_at timestamp with time zone, is_current boolean, device_name text, platform text)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'auth', 'public'
AS $function$
  select s.id, s.user_agent, host(s.ip)::text as ip, s.created_at,
         coalesce(s.refreshed_at::timestamptz, s.updated_at) as refreshed_at,
         (s.id::text = (auth.jwt() ->> 'session_id')) as is_current,
         sd.device_name, sd.platform
  from auth.sessions s
  left join public.session_devices sd on sd.session_id = s.id
  where s.user_id = auth.uid()
  order by (s.id::text = (auth.jwt() ->> 'session_id')) desc,
           coalesce(s.refreshed_at::timestamptz, s.updated_at) desc;
$function$

