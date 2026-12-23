BEGIN;
CREATE TABLE IF NOT EXISTS public.guardian_consent_table (
  consent_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id       uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  guardian_email text NOT NULL,
  token_hash     text NOT NULL UNIQUE,
  status         text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'declined', 'withdrawn', 'replaced')),
  guardian_name  text,
  locale         text NOT NULL DEFAULT 'en',
  requested_at   timestamptz NOT NULL DEFAULT now(),
  decided_at     timestamptz,
  withdrawn_at   timestamptz
);
CREATE INDEX IF NOT EXISTS guardian_consent_user_idx ON public.guardian_consent_table (users_id, requested_at DESC);
ALTER TABLE public.guardian_consent_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.guardian_consent_table FROM anon, authenticated;
COMMENT ON TABLE public.guardian_consent_table IS '_consent_01 (D15): a parent or guardian approving an under-18 account. Only definer functions touch it; token_hash is sha256 of the emailed link token.';

CREATE OR REPLACE FUNCTION public._consent_needed(p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  -- _consent_01 (D15): an account under 18 (or with no readable date of birth) with no approved consent.
  SELECT p_uid IS NOT NULL
     AND EXISTS (SELECT 1 FROM users_table u WHERE u.users_id = p_uid)
     AND NOT public._share_is_adult(p_uid)
     AND NOT EXISTS (SELECT 1 FROM guardian_consent_table c WHERE c.users_id = p_uid AND c.status = 'approved')
$function$;

CREATE OR REPLACE FUNCTION public.consent_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: what an account waiting for a guardian may still call (the consent screen and the session).
  SELECT coalesce(p_path, '') ~ '^/rpc/(guardian_consent_[a-z_]+|get_user_record|get_user_login_record|get_partial_user_record|has_login_pin|session_[a-z_]+|register_session_device|get_my_sessions|revoke_my_session|location_gate|gate_new_session)$';
$function$;

CREATE OR REPLACE FUNCTION public._consent_mask(p_email text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN position('@' in coalesce(p_email, '')) > 1
              THEN left(p_email, 1) || repeat('*', greatest(1, least(6, position('@' in p_email) - 2))) || substr(p_email, position('@' in p_email))
              ELSE '' END
$function$;

CREATE OR REPLACE FUNCTION public.guardian_consent_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE v_uid uuid := auth.uid(); c guardian_consent_table;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Consent.not_signed_in'); END IF;
  SELECT * INTO c FROM guardian_consent_table WHERE users_id = v_uid AND status <> 'replaced' ORDER BY requested_at DESC LIMIT 1;
  RETURN jsonb_build_object(
    'status', 'Consent.ok',
    'needed', public._consent_needed(v_uid),
    'state', COALESCE(c.status, 'none'),
    'email', public._consent_mask(c.guardian_email),
    'requested_at', c.requested_at,
    'resend_at', CASE WHEN c.status = 'pending' THEN c.requested_at + interval '60 seconds' END);
END;
$function$;

CREATE OR REPLACE FUNCTION public.guardian_consent_request(p_email text, p_locale text DEFAULT 'en')
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'net'
AS $function$
DECLARE
  v_uid uuid := auth.uid(); v_email text := lower(trim(coalesce(p_email, '')));
  v_token text; v_name text; v_own text; v_age int; v_recent int; v_last timestamptz;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Consent.not_signed_in'); END IF;
  IF NOT public._consent_needed(v_uid) THEN RETURN jsonb_build_object('status', 'Consent.not_needed'); END IF;
  IF v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' OR length(v_email) > 254 THEN RETURN jsonb_build_object('status', 'Consent.bad_email'); END IF;
  SELECT split_part(trim(u.users_names), ' ', 1), lower(u.users_email),
         CASE WHEN u.users_dob ~ '^\d{4}-\d{2}-\d{2}' THEN extract(year FROM age(current_date, substr(u.users_dob, 1, 10)::date))::int END
    INTO v_name, v_own, v_age FROM users_table u WHERE u.users_id = v_uid;
  IF v_email = v_own THEN RETURN jsonb_build_object('status', 'Consent.own_email'); END IF;
  SELECT count(*), max(requested_at) INTO v_recent, v_last FROM guardian_consent_table
   WHERE users_id = v_uid AND requested_at > now() - interval '24 hours';
  IF v_last > now() - interval '60 seconds' THEN RETURN jsonb_build_object('status', 'Consent.wait', 'resend_at', v_last + interval '60 seconds'); END IF;
  IF v_recent >= 5 THEN RETURN jsonb_build_object('status', 'Consent.too_many'); END IF;

  UPDATE guardian_consent_table SET status = 'replaced' WHERE users_id = v_uid AND status = 'pending';
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  INSERT INTO guardian_consent_table (users_id, guardian_email, token_hash, locale)
  VALUES (v_uid, v_email, encode(extensions.digest(v_token, 'sha256'), 'hex'), CASE WHEN p_locale = 'fr' THEN 'fr' ELSE 'en' END);

  -- The link goes only to the guardian's inbox; the child never sees the token.
  BEGIN
    PERFORM net.http_post(
      url := 'https://alvrcmblmuxsthzodxwsif6vju0koxgu.lambda-url.eu-north-1.on.aws/',
      headers := jsonb_build_object('Content-Type', 'application/json'),
      body := jsonb_build_object('secret', public.notify_secret(), 'event', 'guardian_consent', 'email', v_email,
                                 'token', v_token, 'child_name', v_name, 'child_age', v_age,
                                 'locale', CASE WHEN p_locale = 'fr' THEN 'fr' ELSE 'en' END));
  EXCEPTION WHEN others THEN NULL;
  END;
  RETURN jsonb_build_object('status', 'Consent.sent', 'email', public._consent_mask(v_email), 'resend_at', now() + interval '60 seconds');
END;
$function$;

CREATE OR REPLACE FUNCTION public.guardian_consent_view(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE c guardian_consent_table; v_name text; v_age int;
BEGIN
  SELECT * INTO c FROM guardian_consent_table
   WHERE token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex');
  IF c.consent_id IS NULL OR c.status = 'replaced' THEN RETURN jsonb_build_object('status', 'Consent.link_invalid'); END IF;
  IF c.status = 'pending' AND c.requested_at < now() - interval '14 days' THEN RETURN jsonb_build_object('status', 'Consent.link_expired'); END IF;
  SELECT split_part(trim(u.users_names), ' ', 1),
         CASE WHEN u.users_dob ~ '^\d{4}-\d{2}-\d{2}' THEN extract(year FROM age(current_date, substr(u.users_dob, 1, 10)::date))::int END
    INTO v_name, v_age FROM users_table u WHERE u.users_id = c.users_id;
  RETURN jsonb_build_object('status', 'Consent.view', 'state', c.status, 'child_name', v_name, 'child_age', v_age,
                            'guardian_name', c.guardian_name, 'decided_at', c.decided_at, 'locale', c.locale);
END;
$function$;

CREATE OR REPLACE FUNCTION public.guardian_consent_decide(p_token text, p_decision text, p_guardian_name text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE c guardian_consent_table; v_name text := nullif(trim(coalesce(p_guardian_name, '')), '');
BEGIN
  SELECT * INTO c FROM guardian_consent_table
   WHERE token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex') FOR UPDATE;
  IF c.consent_id IS NULL OR c.status = 'replaced' THEN RETURN jsonb_build_object('status', 'Consent.link_invalid'); END IF;
  IF p_decision IN ('approve', 'decline') THEN
    IF c.status <> 'pending' THEN RETURN jsonb_build_object('status', 'Consent.already', 'state', c.status); END IF;
    IF c.requested_at < now() - interval '14 days' THEN RETURN jsonb_build_object('status', 'Consent.link_expired'); END IF;
    IF p_decision = 'approve' AND (v_name IS NULL OR length(v_name) < 2 OR length(v_name) > 80) THEN
      RETURN jsonb_build_object('status', 'Consent.name_needed');
    END IF;
    UPDATE guardian_consent_table SET status = CASE WHEN p_decision = 'approve' THEN 'approved' ELSE 'declined' END,
           guardian_name = v_name, decided_at = now() WHERE consent_id = c.consent_id;
    RETURN jsonb_build_object('status', 'Consent.done', 'state', CASE WHEN p_decision = 'approve' THEN 'approved' ELSE 'declined' END);
  ELSIF p_decision = 'withdraw' THEN
    IF c.status <> 'approved' THEN RETURN jsonb_build_object('status', 'Consent.already', 'state', c.status); END IF;
    UPDATE guardian_consent_table SET status = 'withdrawn', withdrawn_at = now() WHERE consent_id = c.consent_id;
    RETURN jsonb_build_object('status', 'Consent.done', 'state', 'withdrawn');
  END IF;
  RETURN jsonb_build_object('status', 'Consent.bad_decision');
END;
$function$;

REVOKE ALL ON FUNCTION public._consent_needed(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guardian_consent_status() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.guardian_consent_request(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.guardian_consent_view(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.guardian_consent_decide(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.guardian_consent_status() TO authenticated;
GRANT EXECUTE ON FUNCTION public.guardian_consent_request(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.guardian_consent_view(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.guardian_consent_decide(text, text, text) TO anon, authenticated;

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
  -- _consent_01 (D15): an account under 18 waits for a guardian; only the consent screen and the session work.
  IF public._consent_needed(auth.uid()) AND NOT public.consent_allowed_path(current_setting('request.path', true)) THEN
    RAISE sqlstate 'PGRST' USING
      message = json_build_object('code', 'AX_GUARDIAN_CONSENT', 'message', 'A parent or guardian needs to approve this account')::text,
      detail = json_build_object('status', 403, 'headers', json_build_object())::text;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: a guardian may approve from a browser that holds a guest session.
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$' OR coalesce(p_path, '') ~ '^/rpc/guardian_consent_(view|decide)$';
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

  -- _consent_01 (D15): an account under 18 without a guardian's approval does nothing through the Lambdas.
  IF v_status IS NULL AND public._consent_needed(v_uid) THEN
    v_status := 'Consent.required';
  END IF;

  RETURN QUERY SELECT v_uid, v_country, v_gender, v_age, v_status;
END $function$;

DO $t$ DECLARE v_kid uuid; v_adult uuid; r jsonb; v_code text; n int;
BEGIN
  SELECT users_id INTO v_kid FROM users_table WHERE _share_is_adult(users_id) LIMIT 1;
  SELECT users_id INTO v_adult FROM users_table WHERE _share_is_adult(users_id) AND users_id <> v_kid LIMIT 1;
  UPDATE users_table SET users_dob = to_char(current_date - interval '13 years', 'YYYY-MM-DD') WHERE users_id = v_kid;
  IF NOT _consent_needed(v_kid) THEN RAISE EXCEPTION 'TEST 13-year-old not held'; END IF;
  IF _consent_needed(v_adult) THEN RAISE EXCEPTION 'TEST adult held'; END IF;
  IF _consent_needed(NULL) THEN RAISE EXCEPTION 'TEST anon held'; END IF;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_kid, 'role', 'authenticated')::text, true);
  r := guardian_consent_status();
  IF NOT (r->>'needed')::boolean OR r->>'state' <> 'none' THEN RAISE EXCEPTION 'TEST status before: %', r; END IF;
  IF guardian_consent_request('not-an-email')->>'status' <> 'Consent.bad_email' THEN RAISE EXCEPTION 'TEST bad email accepted'; END IF;
  IF guardian_consent_request((SELECT users_email FROM users_table WHERE users_id = v_kid))->>'status' <> 'Consent.own_email' THEN RAISE EXCEPTION 'TEST own email accepted'; END IF;
  r := guardian_consent_request('parent.check@example.com', 'en');
  IF r->>'status' <> 'Consent.sent' OR r->>'email' <> 'p******@example.com' THEN RAISE EXCEPTION 'TEST request: %', r; END IF;
  IF r::text ~ '[0-9a-f]{64}' THEN RAISE EXCEPTION 'TEST token leaked to the child'; END IF;
  IF guardian_consent_request('parent.check@example.com')->>'status' <> 'Consent.wait' THEN RAISE EXCEPTION 'TEST no cooldown'; END IF;
  SELECT count(*) INTO n FROM net.http_request_queue WHERE url LIKE '%alvrcmblmuxsthzodxwsif6vju0koxgu%' AND convert_from(body, 'UTF8') LIKE '%guardian_consent%';
  IF n < 1 THEN RAISE EXCEPTION 'TEST no email queued'; END IF;

  -- The pre-request hook and the Lambda gate.
  PERFORM set_config('request.path', '/rpc/fetch_topics', true);
  BEGIN PERFORM enforce_request(); v_code := 'passed'; EXCEPTION WHEN others THEN v_code := SQLERRM; END;
  IF v_code NOT LIKE '%AX_GUARDIAN_CONSENT%' AND v_code NOT LIKE '%AX_APP_LOCKED%' THEN RAISE EXCEPTION 'TEST hook let it through: %', v_code; END IF;
  IF NOT consent_allowed_path('/rpc/guardian_consent_status') OR consent_allowed_path('/rpc/fetch_topics') OR consent_allowed_path('/users_table') THEN RAISE EXCEPTION 'TEST allow list'; END IF;
  IF (SELECT status FROM gate_check(NULL, 'en', NULL)) IS DISTINCT FROM 'Consent.required' THEN RAISE EXCEPTION 'TEST gate_check'; END IF;

  -- The guardian's link (a known token stands in for the emailed one).
  UPDATE guardian_consent_table SET token_hash = encode(extensions.digest('t0ken', 'sha256'), 'hex') WHERE users_id = v_kid AND status = 'pending';
  PERFORM set_config('request.jwt.claims', '{"role": "anon"}', true);
  r := guardian_consent_view('t0ken');
  IF r->>'state' <> 'pending' OR (r->>'child_age')::int <> 13 THEN RAISE EXCEPTION 'TEST view: %', r; END IF;
  IF guardian_consent_view('wrong')->>'status' <> 'Consent.link_invalid' THEN RAISE EXCEPTION 'TEST wrong token viewed'; END IF;
  IF guardian_consent_decide('t0ken', 'approve', '')->>'status' <> 'Consent.name_needed' THEN RAISE EXCEPTION 'TEST approve without name'; END IF;
  r := guardian_consent_decide('t0ken', 'approve', 'Ngozi Okafor');
  IF r->>'state' <> 'approved' OR _consent_needed(v_kid) THEN RAISE EXCEPTION 'TEST approve: %', r; END IF;
  IF guardian_consent_decide('t0ken', 'decline')->>'status' <> 'Consent.already' THEN RAISE EXCEPTION 'TEST decided twice'; END IF;
  r := guardian_consent_decide('t0ken', 'withdraw');
  IF r->>'state' <> 'withdrawn' OR NOT _consent_needed(v_kid) THEN RAISE EXCEPTION 'TEST withdraw: %', r; END IF;
  RAISE EXCEPTION 'DRYRUN_OK hook said: %', left(v_code, 80);
END $t$;
ROLLBACK;
