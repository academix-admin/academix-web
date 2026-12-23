BEGIN;
CREATE OR REPLACE FUNCTION public.enforce_request()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF public.is_guest() THEN
    IF NOT public.guest_allowed_path(current_setting('request.path', true)) THEN
      RAISE sqlstate 'PGRST' USING
        message = json_build_object('code', 'AX_GUEST_NOT_ALLOWED', 'message', 'Sign up to do this')::text,
        detail = json_build_object('status', 403, 'headers', json_build_object())::text;
    END IF;
    RETURN; -- guests have no PIN, so no idle lock
  END IF;
  PERFORM public.enforce_session();
END;
$function$;

CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$';
$function$;

CREATE OR REPLACE FUNCTION public.gate_check(p_feature text DEFAULT NULL::text, p_locale text DEFAULT 'en'::text, p_user_id uuid DEFAULT NULL::uuid, p_country_override text DEFAULT NULL::text, p_ip inet DEFAULT NULL::inet)
 RETURNS TABLE(users_id uuid, country text, gender text, age text, status text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_service        boolean := (auth.jwt() ->> 'role') = 'service_role' OR session_user = 'supabase_auth_admin';
  v_uid            uuid    := CASE WHEN v_service AND p_user_id IS NOT NULL THEN p_user_id ELSE auth.uid() END;
  v_reg_country text; v_ip_country text; v_country text; v_state text; v_gender text; v_age text;
  v_status text := NULL; v_feature_active boolean;
BEGIN
  IF v_uid IS NOT NULL THEN
    SELECT CASE WHEN ut.users_sex = 'Gender.male' THEN 'm' ELSE 'f' END,
           floor(extract(epoch FROM (now() - ut.users_dob::timestamptz)) / 31557600.0)::int::text,
           (SELECT lower(ct.country_two_iso_code) FROM country_table ct WHERE ct.country_id = ut.country_id)
      INTO v_gender, v_age, v_reg_country
    FROM public.users_table ut WHERE ut.users_id = v_uid;
  END IF;

  IF v_service THEN
    IF p_ip IS NOT NULL THEN
      SELECT r.country_code, r.state_code INTO v_ip_country, v_state FROM public.resolve_ip_geo(p_ip) r;
    END IF;
    v_country := COALESCE(lower(nullif(p_country_override, '')), lower(nullif(v_ip_country, '')), v_reg_country);
  ELSE
    v_country := lower(nullif(current_setting('request.headers', true)::json ->> 'cf-ipcountry', 'XX'));
  END IF;

  IF public.assert_allowed_region(p_ip, p_feature) = 'Region.blocked' THEN
    v_status := 'Region.blocked';
  END IF;

  IF v_status IS NULL AND p_feature IS NOT NULL THEN
    v_feature_active := (public.get_feature_status(p_feature, p_locale, v_gender, v_age, v_country, v_state) ->> 'features_active')::boolean;
    IF NOT COALESCE(v_feature_active, true) THEN
      v_status := 'Feature.unavailable';
    END IF;
  END IF;

  RETURN QUERY SELECT v_uid, v_country, v_gender, v_age, v_status;
END $function$;

DROP FUNCTION IF EXISTS public.guardian_consent_decide(text, text, text);
DROP FUNCTION IF EXISTS public.guardian_consent_view(text);
DROP FUNCTION IF EXISTS public.guardian_consent_request(text, text);
DROP FUNCTION IF EXISTS public.guardian_consent_status();
DROP FUNCTION IF EXISTS public._consent_mask(text);
DROP FUNCTION IF EXISTS public.consent_allowed_path(text);
DROP FUNCTION IF EXISTS public._consent_needed(uuid);
-- guardian_consent_table is kept (it holds consent records); drop it by hand only if none matter.
COMMIT;
