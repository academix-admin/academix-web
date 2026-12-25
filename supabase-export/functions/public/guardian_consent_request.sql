-- schema:   public
-- function: guardian_consent_request(p_email text, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.guardian_consent_request(p_email text, p_locale text DEFAULT 'en'::text)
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
$function$

