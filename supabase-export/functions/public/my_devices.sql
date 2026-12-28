-- schema:   public
-- function: my_devices(p_after jsonb, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.my_devices(p_after jsonb DEFAULT NULL::jsonb, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  WITH mine AS (
    SELECT s.id, s.user_agent, host(s.ip) AS ip, d.device_name, d.platform, s.id::text = (auth.jwt() ->> 'session_id') AS here,
           -- the sign-in service keeps refreshed_at without a zone, in UTC
           greatest(s.created_at, s.updated_at, s.refreshed_at AT TIME ZONE 'UTC') AS used_at
      FROM auth.sessions s LEFT JOIN public.session_devices d ON d.session_id = s.id
     WHERE s.user_id = auth.uid()
  ), others AS (
    SELECT m.*, row_number() OVER (ORDER BY m.used_at DESC, m.id DESC) AS k FROM mine m
     WHERE m.here IS NOT TRUE
       AND (p_after IS NULL OR (m.used_at, m.id) < ((p_after ->> 'at')::timestamptz, (p_after ->> 'id')::uuid))
     ORDER BY m.used_at DESC, m.id DESC
     LIMIT least(greatest(coalesce(p_limit, 20), 1), 50) + 1
  ), said AS (
    SELECT id, here, used_at, jsonb_build_object('id', id, 'user_agent', user_agent, 'ip', ip, 'device_name', device_name, 'platform', platform, 'used_at', used_at) AS j FROM mine
  )
  SELECT jsonb_build_object('status', 'Devices.ok',
    'here', (SELECT j FROM said WHERE here LIMIT 1),
    'total', (SELECT count(*) FROM mine),
    'unused', (SELECT count(*) FROM mine WHERE here IS NOT TRUE AND used_at < now() - interval '30 days'),
    'devices', COALESCE((SELECT jsonb_agg(s.j ORDER BY o.k) FROM others o JOIN said s USING (id) WHERE o.k <= least(greatest(coalesce(p_limit, 20), 1), 50)), '[]'::jsonb),
    'more', (SELECT count(*) FROM others) > least(greatest(coalesce(p_limit, 20), 1), 50))
$function$

