-- schema:   public
-- function: tell_us(p_kind text, p_body text, p_place text, p_about text, p_device text, p_locale text, p_email text, p_app text, p_picture text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.tell_us(p_kind text, p_body text, p_place text DEFAULT ''::text, p_about text DEFAULT NULL::text, p_device text DEFAULT ''::text, p_locale text DEFAULT 'en'::text, p_email text DEFAULT NULL::text, p_app text DEFAULT 'web'::text, p_picture text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_me uuid := (SELECT users_id FROM users_table WHERE users_id = auth.uid());
  v_body text := btrim(coalesce(p_body, '')); v_email text := lower(nullif(btrim(coalesce(p_email, '')), ''));
  v_mark text; v_id uuid; v_no bigint; v_about uuid; v_wrong text := _tell_wrong(v_body, p_picture, v_me, 5);
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('broken', 'money', 'question', 'idea') THEN RETURN '{"status": "Tell.bad"}'; END IF;
  IF v_wrong IS NOT NULL THEN RETURN jsonb_build_object('status', v_wrong); END IF;
  IF v_me IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtext('tell_us:' || v_me));
    IF (SELECT count(*) FROM tell_us_table WHERE users_id = v_me AND created_at > now() - interval '1 day') >= 10 THEN RETURN '{"status": "Tell.too_many"}'; END IF;
    v_email := NULL;
    IF p_about ~ '^[0-9a-f-]{36}$' THEN
      SELECT transaction_id INTO v_about FROM transaction_table t WHERE t.transaction_id = p_about::uuid
         AND EXISTS (SELECT 1 FROM payment_profile_table p WHERE p.payment_profile_id IN (t.payment_profile_sender_id, t.payment_profile_receiver_id) AND p.users_id = v_me);
    END IF;
  ELSE
    IF v_email IS NOT NULL AND v_email !~ '^[^\s@<>"]+@[^\s@<>"]+\.[a-z]{2,}$' THEN RETURN '{"status": "Tell.email"}'; END IF;
    v_mark := md5((now() AT TIME ZONE 'UTC')::date || coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip', '-'));
    PERFORM pg_advisory_xact_lock(hashtext('tell_us:visitors'));
    IF (SELECT count(*) FROM tell_us_table WHERE mark = v_mark) >= 5
       OR (SELECT count(*) FROM tell_us_table WHERE users_id IS NULL AND created_at > now() - interval '1 day') >= 500 THEN RETURN '{"status": "Tell.too_many"}'; END IF;
  END IF;
  INSERT INTO tell_us_table (users_id, reply_email, kind, place, about, device, locale, mark)
  VALUES (v_me, v_email, p_kind, left(coalesce(p_place, ''), 200), v_about, left(concat_ws(' ', left(p_app, 40), p_device), 240), lower(left(coalesce(p_locale, 'en'), 2)), v_mark)
  RETURNING tell_id, tell_no INTO v_id, v_no;
  INSERT INTO tell_us_line_table (tell_id, team, written_by, body, picture) VALUES (v_id, false, v_me, v_body, p_picture);
  PERFORM _help_call(v_id);
  RETURN jsonb_build_object('status', 'Tell.sent', 'id', v_id, 'no', v_no);
END $function$

