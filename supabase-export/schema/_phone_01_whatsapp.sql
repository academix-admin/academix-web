-- _phone_01_whatsapp: a phone number counts only when its owner has typed a code we sent to it on WhatsApp (owner, 30 Dec 2026). Until now
-- any made-up number passed, and the free first game, adverts, gifts, hunts, answer checks and withdrawals leaned on it.
-- One number proves one account. Nothing changes for anybody until platform_config_table.phone_code_on is 'true' (it goes in as 'false'),
-- and that waits for: the WhatsApp number's id in phone_code_sender, its key in the vault as whatsapp_token, and the approved template.
-- The code is made, sent and checked here, so web and app share one rule and no key leaves the database.
BEGIN;
SET LOCAL lock_timeout = '4s';
INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('phone_code_on', 'false', 'Phone numbers must be proved by a WhatsApp code before they earn or withdraw (_phone_01). Turn on only when codes arrive.'),
  ('phone_code_sender', '', 'Meta''s id of the WhatsApp number the codes come from (_phone_01). Its key is whatsapp_token in the vault.'),
  ('phone_code_template', 'academix_code', 'The approved authentication template, in en and fr (_phone_01).'),
  ('phone_code_daily', '2000', 'Most codes a day from everybody: what one bad day can cost (_phone_01).')
ON CONFLICT (config_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS personal.phone_proof_table (
  users_id uuid PRIMARY KEY REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  phone text NOT NULL UNIQUE,                -- digits only, with the country's code
  proved_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS personal.phone_code_table (
  code_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  phone text NOT NULL,
  code_hash text NOT NULL,
  place text NOT NULL,                       -- the address it was asked from, hashed
  tries int NOT NULL DEFAULT 0,
  sent_at timestamptz NOT NULL DEFAULT now(),
  used_at timestamptz,
  request_id bigint                          -- pg_net's, to read what WhatsApp answered
);
CREATE INDEX IF NOT EXISTS phone_code_user_idx ON personal.phone_code_table (users_id, sent_at DESC);
CREATE INDEX IF NOT EXISTS phone_code_phone_idx ON personal.phone_code_table (phone, sent_at);
CREATE INDEX IF NOT EXISTS phone_code_place_idx ON personal.phone_code_table (place, sent_at);
CREATE INDEX IF NOT EXISTS phone_code_sent_idx ON personal.phone_code_table (sent_at);
ALTER TABLE personal.phone_proof_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE personal.phone_code_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON personal.phone_proof_table, personal.phone_code_table FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._phone_digits(p_phone text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path TO '' AS $f$ SELECT nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '') $f$;

CREATE OR REPLACE FUNCTION public._phone_code_on() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $f$
  SELECT EXISTS (SELECT 1 FROM public.platform_config_table WHERE config_key = 'phone_code_on' AND config_value = 'true') $f$;

-- The number on the account now is the one that was proved: changing it by any road undoes the proof.
CREATE OR REPLACE FUNCTION public._phone_proved(p_user uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $f$
  SELECT EXISTS (SELECT 1 FROM personal.phone_proof_table f JOIN public.users_table u ON u.users_id = f.users_id
                  WHERE f.users_id = p_user AND f.phone = public._phone_digits(u.users_phone)) $f$;

CREATE OR REPLACE FUNCTION public._can_earn(p_user uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT EXISTS (SELECT 1 FROM users_table WHERE users_id = p_user AND coalesce(trim(users_phone), '') <> '')
     AND (NOT _phone_code_on() OR _phone_proved(p_user)) $f$;

-- What the phone page and Edit profile show. `waiting` is a code already on its way, so a reload lands on the boxes.
CREATE OR REPLACE FUNCTION public.phone_state() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_user uuid := auth.uid(); c personal.phone_code_table;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Phone.not_signed_in'); END IF;
  SELECT * INTO c FROM personal.phone_code_table WHERE users_id = v_user ORDER BY sent_at DESC LIMIT 1;
  RETURN jsonb_build_object('status', 'Phone.ok', 'on', public._phone_code_on(), 'proved', public._phone_proved(v_user),
    'fixed', EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_user AND users_login_type = 'UserLoginType.phone'),
    'waiting', CASE WHEN c.used_at IS NULL AND c.tries < 5 AND c.sent_at > now() - interval '10 minutes'
                    THEN jsonb_build_object('phone', '+' || c.phone, 'again_in', greatest(0, ceil(60 - extract(epoch FROM now() - c.sent_at)))::int) END);
END $f$;

-- Sends a code. Limits: one a minute and 5 a day for a person, 5 a day to a number, 100 an hour from one address (a school shares one), and
-- phone_code_daily for everybody. Whether the number is somebody else's is only said after the code, to the person holding that phone.
CREATE OR REPLACE FUNCTION public.phone_code_send(p_phone text, p_locale text DEFAULT 'en') RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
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
END $f$;

-- The code typed. Only the newest one works, for 10 minutes and 5 tries. A right one puts the number on the account, proved.
CREATE OR REPLACE FUNCTION public.phone_code_check(p_code text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_user uuid := auth.uid(); c personal.phone_code_table; v_old text;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Phone.not_signed_in'); END IF;
  SELECT * INTO c FROM personal.phone_code_table WHERE users_id = v_user ORDER BY sent_at DESC LIMIT 1 FOR UPDATE;
  IF NOT FOUND OR c.used_at IS NOT NULL OR c.tries >= 5 OR c.sent_at < now() - interval '10 minutes' THEN RETURN jsonb_build_object('status', 'Phone.expired'); END IF;
  IF encode(extensions.digest(c.code_id::text || public._phone_digits(p_code), 'sha256'), 'hex') IS DISTINCT FROM c.code_hash THEN
    UPDATE personal.phone_code_table SET tries = tries + 1 WHERE code_id = c.code_id;
    RETURN jsonb_build_object('status', CASE WHEN c.tries >= 4 THEN 'Phone.expired' ELSE 'Phone.wrong' END, 'left', 4 - c.tries);
  END IF;
  UPDATE personal.phone_code_table SET used_at = now() WHERE code_id = c.code_id;
  BEGIN
    INSERT INTO personal.phone_proof_table AS f (users_id, phone) VALUES (v_user, c.phone)
    ON CONFLICT (users_id) DO UPDATE SET phone = excluded.phone, proved_at = now();
  EXCEPTION WHEN unique_violation THEN RETURN jsonb_build_object('status', 'Phone.taken'); END;
  SELECT users_phone INTO v_old FROM public.users_table WHERE users_id = v_user FOR UPDATE;
  IF public._phone_digits(v_old) IS DISTINCT FROM c.phone THEN UPDATE public.users_table SET users_phone = '+' || c.phone WHERE users_id = v_user; END IF;
  PERFORM public.log_security_event('phone.proved', v_user, nullif(auth.jwt()->>'session_id', '')::uuid, 'rpc', NULL, NULL,
    jsonb_build_object('ends', right(c.phone, 4), 'changed', public._phone_digits(v_old) IS DISTINCT FROM c.phone));
  RETURN jsonb_build_object('status', 'Phone.proved', 'phone', '+' || c.phone);
END $f$;

-- The free first game: a number that is there but not proved is asked for like a missing one. Nothing else in it changes.
DO $d$
DECLARE v text := replace(pg_get_functiondef('public._first_game_offer(uuid)'::regprocedure), chr(13), ''); v_new text;
BEGIN
  IF position('_can_earn(p_user)' IN v) = 0 THEN
    v_new := replace(v, 'IF u.phone IS NULL THEN RETURN', 'IF u.phone IS NULL OR NOT _can_earn(p_user) THEN RETURN');
    IF v_new = v THEN RAISE EXCEPTION '_first_game_offer is not the one this was written for'; END IF;
    EXECUTE v_new;
  END IF;
END $d$;

-- Withdrawals, where they are made: no page, app or service can go round it.
CREATE OR REPLACE FUNCTION public._withdraw_hold_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_until timestamptz;
BEGIN
  SELECT max(p.withdraw_hold_until) INTO v_until FROM public.payment_profile_table f JOIN personal.users_login_pin_table p ON p.users_id = f.users_id
   WHERE f.payment_profile_id IN (NEW.payment_profile_sender_id, NEW.payment_profile_receiver_id) AND p.withdraw_hold_until > now();
  -- make_payment reads the time after the colon to say when.
  IF v_until IS NOT NULL THEN RAISE EXCEPTION 'withdraw_hold:%', to_char(v_until AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') USING errcode = 'P0001'; END IF;
  -- _phone_01: money leaves only an account whose phone number is proved.
  IF public._phone_code_on() AND EXISTS (SELECT 1 FROM public.payment_profile_table f WHERE f.payment_profile_id IN (NEW.payment_profile_sender_id, NEW.payment_profile_receiver_id)
       AND NOT public._phone_proved(f.users_id)) THEN RAISE EXCEPTION 'phone_needed' USING errcode = 'P0001'; END IF;
  RETURN NEW;
END $f$;

REVOKE ALL ON FUNCTION public._phone_digits(text), public._phone_code_on(), public._phone_proved(uuid), public._can_earn(uuid), public._withdraw_hold_guard(),
  public.phone_state(), public.phone_code_send(text, text), public.phone_code_check(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.phone_state(), public.phone_code_send(text, text), public.phone_code_check(text) TO authenticated;
COMMIT;
