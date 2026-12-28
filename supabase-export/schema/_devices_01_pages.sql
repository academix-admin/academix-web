-- _devices_01: where I am signed in, 20 at a time (owner, 27 Dec 2026: "topic does not have searching and pagination just like some other parts").
-- A sign-in never ends by itself, so the list only grows: `my_devices` gives this device, the counts and one page of the others; `end_unused_devices`
-- signs out every other place not used for 30 days. New functions only: get_my_sessions and revoke_my_session stay for what is live now.
BEGIN;
CREATE OR REPLACE FUNCTION public.my_devices(p_after jsonb DEFAULT NULL, p_limit integer DEFAULT 20) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $f$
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
$f$;
REVOKE ALL ON FUNCTION public.my_devices(jsonb, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_devices(jsonb, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.end_unused_devices() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_me uuid := auth.uid(); v_here text := auth.jwt() ->> 'session_id'; v_ids uuid[];
BEGIN
  -- Without knowing which device asks, it could sign out the one in the person's hand.
  IF v_me IS NULL OR v_here IS NULL THEN RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode = '42501'; END IF;
  WITH gone AS (
    DELETE FROM auth.sessions s WHERE s.user_id = v_me AND s.id::text <> v_here
       AND greatest(s.created_at, s.updated_at, s.refreshed_at AT TIME ZONE 'UTC') < now() - interval '30 days' RETURNING s.id
  ) SELECT array_agg(id) INTO v_ids FROM gone;
  IF v_ids IS NOT NULL THEN
    DELETE FROM public.session_locks l WHERE l.user_id = v_me AND l.session_id = ANY (v_ids);
    PERFORM public.log_security_event('session.revoked_unused', v_me, v_here::uuid, 'system', NULL, NULL, jsonb_build_object('count', cardinality(v_ids)));
  END IF;
  RETURN jsonb_build_object('status', 'Devices.ok', 'ended', COALESCE(cardinality(v_ids), 0));
END $f$;
REVOKE ALL ON FUNCTION public.end_unused_devices() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.end_unused_devices() TO authenticated, service_role;
COMMIT;
