-- schema:   public
-- function: end_unused_devices()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.end_unused_devices()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
END $function$

