-- _signin_01_unknown_country: a first visit from an address we have never seen can start (guests and new Google accounts).
BEGIN;
CREATE OR REPLACE FUNCTION public.gate_new_session()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_status text;
  v_country text;
BEGIN
  BEGIN
    PERFORM public.request_ip_geo(NEW.ip);   -- lazy GeoIP: resolve this IP asynchronously
    SELECT status, country INTO v_status, v_country
      FROM public.gate_check('Features.sign_in', 'en', NEW.user_id, NULL, NEW.ip);
    -- _signin_01: a guest, or a new Google account, has no profile to take a country from, and an address seen for
    -- the first time has none yet. Unknown is not refused: refusing also undid the lookup, so it stayed unknown for
    -- good. Blocked addresses are still refused above, and every paid action checks the country again by itself.
    IF v_status = 'Feature.unavailable' AND v_country IS NULL
       AND EXISTS (SELECT 1 FROM public.features_table WHERE features_checker = 'Features.sign_in' AND features_active) THEN
      v_status := NULL;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_status := NULL;  -- fail-open
  END;

  IF v_status IS NOT NULL THEN
    RAISE EXCEPTION 'AX_SIGNIN_GATE:%', v_status USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$function$;
COMMIT;
