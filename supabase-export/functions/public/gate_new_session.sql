-- schema:   public
-- function: gate_new_session()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.gate_new_session()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_status text;
BEGIN
  BEGIN
    PERFORM public.request_ip_geo(NEW.ip);   -- lazy GeoIP: resolve this IP asynchronously
    SELECT status INTO v_status
      FROM public.gate_check('Features.sign_in', 'en', NEW.user_id, NULL, NEW.ip);
  EXCEPTION WHEN OTHERS THEN
    v_status := NULL;  -- fail-open
  END;

  IF v_status IS NOT NULL THEN
    RAISE EXCEPTION 'AX_SIGNIN_GATE:%', v_status USING ERRCODE = 'P0001';
  END IF;

  RETURN NEW;
END;
$function$

