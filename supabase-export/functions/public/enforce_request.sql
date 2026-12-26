-- schema:   public
-- function: enforce_request()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.enforce_request()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  -- _lock_01: functions that only the server calls are not for a browser, whatever they are granted.
  IF COALESCE(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb->>'role', 'anon') <> 'service_role'
     AND public._internal_path(current_setting('request.path', true)) THEN
    RAISE sqlstate 'PGRST' USING
      message = json_build_object('code', 'AX_INTERNAL', 'message', 'Not available')::text,
      detail = json_build_object('status', 403, 'headers', json_build_object())::text;
  END IF;
  IF public.is_guest() THEN
    IF NOT public.guest_allowed_path(current_setting('request.path', true)) THEN
      RAISE sqlstate 'PGRST' USING
        message = json_build_object('code', 'AX_GUEST_NOT_ALLOWED', 'message', 'Sign up to do this')::text,
        detail = json_build_object('status', 403, 'headers', json_build_object())::text;
    END IF;
    RETURN; -- guests have no PIN, so no idle lock
  END IF;
  PERFORM public.enforce_session();
  -- _consent_01 (D15): an account under 18 waits for a guardian; only the consent screen and the session work.
  IF public._consent_needed(auth.uid()) AND NOT public.consent_allowed_path(current_setting('request.path', true)) THEN
    RAISE sqlstate 'PGRST' USING
      message = json_build_object('code', 'AX_GUARDIAN_CONSENT', 'message', 'A parent or guardian needs to approve this account')::text,
      detail = json_build_object('status', 403, 'headers', json_build_object())::text;
  END IF;
END;
$function$

