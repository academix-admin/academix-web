-- schema:   public
-- function: phone_code_send(p_phone text, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.phone_code_send(p_phone text, p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_user uuid := auth.uid(); v_phone text := public._phone_digits(p_phone); v_code text; v_id uuid := gen_random_uuid(); v_request bigint; v_last timestamptz;
  v_place text := md5('phone:' || coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip', '-'));
  v_day timestamptz := now() - interval '1 day'; v_token text; u record; v_bad int; v_all int;
  c jsonb := (SELECT jsonb_object_agg(config_key, config_value) FROM public.platform_config_table WHERE config_key LIKE 'phone_code%');
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Phone.not_signed_in'); END IF;
  SELECT decrypted_secret INTO v_token FROM vault.decrypted_secrets WHERE name = 'whatsapp_token' LIMIT 1;
  IF NOT public._phone_code_on() OR coalesce(v_token, '') = '' OR coalesce(c->>'phone_code_sender', '') = '' THEN RETURN jsonb_build_object('status', 'Phone.off'); END IF;
  IF v_phone IS NULL OR NOT EXISTS (SELECT 1 FROM public.country_table k WHERE k.country_visible AND v_phone LIKE public._phone_digits(k.country_phone_code) || '%'
       AND length(v_phone) = length(public._phone_digits(k.country_phone_code)) + k.country_phone_digit) THEN RETURN jsonb_build_object('status', 'Phone.invalid'); END IF;
  SELECT users_login_type AS kind, public._phone_digits(users_phone) AS phone INTO u FROM public.users_table WHERE users_id = v_user;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Phone.not_signed_in'); END IF;
  IF u.kind = 'UserLoginType.phone' AND u.phone IS DISTINCT FROM v_phone THEN RETURN jsonb_build_object('status', 'Phone.fixed'); END IF;
  IF u.phone = v_phone AND public._phone_proved(v_user) THEN RETURN jsonb_build_object('status', 'Phone.proved'); END IF;

  -- One at a time for a person and for a number, so many taps at once cannot slip past the counts.
  PERFORM pg_advisory_xact_lock(hashtext('phone_code:' || v_user));
  PERFORM pg_advisory_xact_lock(hashtext('phone_code:' || v_phone));
  SELECT max(sent_at) INTO v_last FROM personal.phone_code_table WHERE users_id = v_user;
  IF v_last > now() - interval '60 seconds' THEN
    RETURN jsonb_build_object('status', 'Phone.soon', 'again_in', ceil(60 - extract(epoch FROM now() - v_last))::int);
  END IF;
  IF (SELECT count(*) FROM personal.phone_code_table WHERE users_id = v_user AND sent_at > v_day) >= 5
     OR (SELECT count(*) FROM personal.phone_code_table WHERE phone = v_phone AND sent_at > v_day) >= 5
     OR (SELECT count(*) FROM personal.phone_code_table WHERE place = v_place AND sent_at > now() - interval '1 hour') >= 100 THEN
    RETURN jsonb_build_object('status', 'Phone.many');
  END IF;
  IF (SELECT count(*) FROM personal.phone_code_table WHERE sent_at > v_day) >= coalesce(nullif(c->>'phone_code_daily', '')::int, 2000) THEN RETURN jsonb_build_object('status', 'Phone.later'); END IF;
  -- WhatsApp refused or did not answer the last 3 codes of the last 10 minutes (key ended, bill unpaid, their fault): say so instead of
  -- promising a code that will not come. It tries again by itself once those are 10 minutes old.
  SELECT count(*) FILTER (WHERE r.id IS NOT NULL AND (r.status_code IS NULL OR r.status_code IN (401, 403, 429) OR r.status_code >= 500)), count(*) INTO v_bad, v_all
    FROM (SELECT request_id FROM personal.phone_code_table WHERE sent_at > now() - interval '10 minutes' ORDER BY sent_at DESC LIMIT 3) x
    LEFT JOIN net._http_response r ON r.id = x.request_id;
  IF v_all = 3 AND v_bad = 3 THEN RETURN jsonb_build_object('status', 'Phone.down'); END IF;

  v_code := lpad((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint % 1000000)::text, 6, '0');
  v_request := net.http_post(
    url := 'https://graph.facebook.com/v27.0/' || (c->>'phone_code_sender') || '/messages',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_token),
    body := jsonb_build_object('messaging_product', 'whatsapp', 'recipient_type', 'individual', 'to', v_phone, 'type', 'template', 'template', jsonb_build_object(
      'name', c->>'phone_code_template', 'language', jsonb_build_object('code', CASE WHEN p_locale = 'fr' THEN 'fr' ELSE 'en' END),
      'components', jsonb_build_array(
        jsonb_build_object('type', 'body', 'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_code))),
        jsonb_build_object('type', 'button', 'sub_type', 'url', 'index', '0', 'parameters', jsonb_build_array(jsonb_build_object('type', 'text', 'text', v_code)))))),
    timeout_milliseconds := 10000);
  INSERT INTO personal.phone_code_table (code_id, users_id, phone, code_hash, place, request_id)
  VALUES (v_id, v_user, v_phone, encode(extensions.digest(v_id::text || v_code, 'sha256'), 'hex'), v_place, v_request);
  DELETE FROM personal.phone_code_table WHERE users_id = v_user AND sent_at < now() - interval '2 days';
  RETURN jsonb_build_object('status', 'Phone.sent', 'phone', '+' || v_phone, 'again_in', 60);
END $function$

