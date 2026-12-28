-- _tell_01_box: one place to tell Academix anything (ACADEMIX_PLAN XII.1 row 13). A fault, money, a question or an idea goes
-- in the same box, with the page and the payment it was about; one list for the team; the answer comes back as a notification.
--   * Nothing written is changed or deleted: each message is a line, from the person or from the team.
--   * Visitors may write too, with an email if they want an answer. Only the team sees it.
-- Rollback: _tell_01_box.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
CREATE TABLE IF NOT EXISTS public.tell_us_table (
  tell_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id    uuid REFERENCES public.users_table(users_id) ON DELETE CASCADE,   -- NULL: a visitor
  reply_email text CHECK (char_length(reply_email) <= 200),
  kind        text NOT NULL CHECK (kind IN ('broken', 'money', 'question', 'idea')),
  place       text NOT NULL DEFAULT '',                    -- the page they were on, no ids
  about       uuid,                                        -- the payment it is about, only ever their own
  device      text NOT NULL DEFAULT '',                    -- app, version and phone, to find the fault
  locale      text NOT NULL DEFAULT 'en',
  mark        text,                                        -- a visitor's address, one way and per day; blanked after a week
  state       text NOT NULL DEFAULT 'open' CHECK (state IN ('open', 'done')),
  taken_by    uuid REFERENCES public.users_table(users_id) ON DELETE SET NULL,
  taken_at    timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now(),
  last_at     timestamptz NOT NULL DEFAULT now(),
  CHECK (users_id IS NOT NULL OR about IS NULL)
);
CREATE INDEX IF NOT EXISTS tell_us_state_idx ON public.tell_us_table (state, last_at, tell_id);
CREATE INDEX IF NOT EXISTS tell_us_mine_idx ON public.tell_us_table (users_id, last_at DESC, tell_id DESC);
CREATE INDEX IF NOT EXISTS tell_us_mark_idx ON public.tell_us_table (mark) WHERE mark IS NOT NULL;
CREATE INDEX IF NOT EXISTS tell_us_taken_idx ON public.tell_us_table (taken_by);
CREATE TABLE IF NOT EXISTS public.tell_us_line_table (
  line_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tell_id    uuid NOT NULL REFERENCES public.tell_us_table(tell_id) ON DELETE CASCADE,
  team       boolean NOT NULL,
  written_by uuid REFERENCES public.users_table(users_id) ON DELETE SET NULL,
  body       text NOT NULL CHECK (char_length(body) BETWEEN 5 AND 2000),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS tell_us_line_idx ON public.tell_us_line_table (tell_id, line_id);
CREATE INDEX IF NOT EXISTS tell_us_line_by_idx ON public.tell_us_line_table (written_by);
ALTER TABLE public.tell_us_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tell_us_line_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.tell_us_table, public.tell_us_line_table FROM PUBLIC, anon, authenticated;

ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
 ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset', 'team_answer'));

CREATE OR REPLACE FUNCTION public._tell_lines(p_tell uuid) RETURNS jsonb LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', line_id, 'team', team, 'body', body, 'at', created_at) ORDER BY line_id), '[]') FROM tell_us_line_table WHERE tell_id = p_tell $$;
REVOKE ALL ON FUNCTION public._tell_lines(uuid) FROM PUBLIC, anon, authenticated;

/* A new message. An account: 10 a day. A visitor: 5 a day from one address, 500 a day in all. */
CREATE OR REPLACE FUNCTION public.tell_us(p_kind text, p_body text, p_place text DEFAULT '', p_about text DEFAULT NULL, p_device text DEFAULT '', p_locale text DEFAULT 'en', p_email text DEFAULT NULL, p_app text DEFAULT 'web')
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  v_me uuid := (SELECT users_id FROM users_table WHERE users_id = auth.uid());
  v_body text := btrim(coalesce(p_body, '')); v_email text := lower(nullif(btrim(coalesce(p_email, '')), ''));
  v_mark text; v_id uuid; v_about uuid;
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('broken', 'money', 'question', 'idea') THEN RETURN '{"status": "Tell.bad"}'; END IF;
  IF char_length(v_body) < 5 THEN RETURN '{"status": "Tell.short"}'; END IF;
  IF char_length(v_body) > 2000 THEN RETURN '{"status": "Tell.long"}'; END IF;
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
  RETURNING tell_id INTO v_id;
  INSERT INTO tell_us_line_table (tell_id, team, written_by, body) VALUES (v_id, false, v_me, v_body);
  RETURN jsonb_build_object('status', 'Tell.sent', 'id', v_id);
END $$;

/* Another line on a message of mine: it goes back to the team, open. */
CREATE OR REPLACE FUNCTION public.tell_us_more(p_tell uuid, p_body text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v_body text := btrim(coalesce(p_body, ''));
BEGIN
  IF char_length(v_body) < 5 THEN RETURN '{"status": "Tell.short"}'; END IF;
  IF char_length(v_body) > 2000 THEN RETURN '{"status": "Tell.long"}'; END IF;
  PERFORM 1 FROM tell_us_table WHERE tell_id = p_tell AND users_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF (SELECT count(*) FROM tell_us_line_table WHERE written_by = v_me AND NOT team AND created_at > now() - interval '1 day') >= 30 THEN RETURN '{"status": "Tell.too_many"}'; END IF;
  INSERT INTO tell_us_line_table (tell_id, team, written_by, body) VALUES (p_tell, false, v_me, v_body);
  UPDATE tell_us_table SET state = 'open', last_at = now() WHERE tell_id = p_tell;
  RETURN jsonb_build_object('status', 'Tell.sent', 'id', p_tell);
END $$;

/* What I told them, newest first, 20 at a time. The name of who answered is not given: the answer is Academix's. */
CREATE OR REPLACE FUNCTION public.tell_us_mine(p_after jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  WITH page AS (SELECT * FROM tell_us_table WHERE users_id = auth.uid()
      AND (p_after IS NULL OR (last_at, tell_id) < ((p_after ->> 'at')::timestamptz, (p_after ->> 'id')::uuid)) ORDER BY last_at DESC, tell_id DESC LIMIT 21),
  shown AS (SELECT * FROM page ORDER BY last_at DESC, tell_id DESC LIMIT 20)
  SELECT jsonb_build_object('items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', tell_id, 'kind', kind, 'state', state, 'about', about, 'at', last_at, 'lines', _tell_lines(tell_id)) ORDER BY last_at DESC, tell_id DESC) FROM shown), '[]'),
    'next', CASE WHEN (SELECT count(*) FROM page) > 20 THEN (SELECT jsonb_build_object('at', last_at, 'id', tell_id) FROM shown ORDER BY last_at, tell_id LIMIT 1) END) $$;

/* The team's list. Open: who has waited longest comes first. Done: the newest first. */
CREATE OR REPLACE FUNCTION public.tell_desk(p_state text DEFAULT 'open', p_after jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_open boolean := p_state IS DISTINCT FROM 'done'; v_items jsonb; v_at timestamptz := (p_after ->> 'at')::timestamptz; v_id uuid := (p_after ->> 'id')::uuid;
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  WITH page AS (
    (SELECT *, row_number() OVER (ORDER BY last_at, tell_id) AS n FROM tell_us_table WHERE v_open AND state = 'open' AND (p_after IS NULL OR (last_at, tell_id) > (v_at, v_id)) ORDER BY last_at, tell_id LIMIT 31)
    UNION ALL
    (SELECT *, row_number() OVER (ORDER BY last_at DESC, tell_id DESC) FROM tell_us_table WHERE NOT v_open AND state = 'done' AND (p_after IS NULL OR (last_at, tell_id) < (v_at, v_id)) ORDER BY last_at DESC, tell_id DESC LIMIT 31))
  SELECT jsonb_agg(jsonb_build_object('id', p.tell_id, 'kind', p.kind, 'state', p.state, 'place', p.place, 'about', p.about, 'device', p.device, 'locale', p.locale, 'at', p.last_at, 'since', p.created_at,
      'email', p.reply_email, 'from', CASE WHEN u.users_id IS NOT NULL THEN jsonb_build_object('name', u.users_names, 'username', u.users_username, 'image', u.users_image) END,
      'taken', CASE WHEN t.users_id IS NOT NULL THEN jsonb_build_object('username', t.users_username, 'at', p.taken_at, 'me', t.users_id = auth.uid()) END, 'lines', _tell_lines(p.tell_id)) ORDER BY p.n)
    INTO v_items FROM page p LEFT JOIN users_table u ON u.users_id = p.users_id LEFT JOIN users_table t ON t.users_id = p.taken_by;
  v_items := coalesce(v_items, '[]');
  RETURN jsonb_build_object('status', 'Tell.ok', 'waiting', (SELECT count(*) FROM tell_us_table WHERE state = 'open'),
    'next', CASE WHEN jsonb_array_length(v_items) > 30 THEN jsonb_build_object('at', v_items -> 29 -> 'at', 'id', v_items -> 29 -> 'id') END,
    'items', CASE WHEN jsonb_array_length(v_items) > 30 THEN v_items - 30 ELSE v_items END);
END $$;

/* "I'll take it", so two people don't answer the same one; or give it back. Somebody else's stays theirs for a day. */
CREATE OR REPLACE FUNCTION public.tell_take(p_tell uuid, p_on boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v tell_us_table;
BEGIN
  IF NOT _is_examiner(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v.taken_by <> v_me AND v.taken_at > now() - interval '1 day' THEN RETURN '{"status": "Tell.taken"}'; END IF;
  UPDATE tell_us_table SET taken_by = CASE WHEN p_on THEN v_me END, taken_at = CASE WHEN p_on THEN now() END WHERE tell_id = p_tell;
  RETURN '{"status": "Tell.ok"}';
END $$;

/* The answer, and whether that settles it. No words is allowed only to settle (a visitor answered by email, a thank-you). */
CREATE OR REPLACE FUNCTION public.tell_answer(p_tell uuid, p_body text, p_done boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v tell_us_table; v_body text := btrim(coalesce(p_body, '')); v_line bigint;
BEGIN
  IF NOT _is_examiner(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v.taken_by <> v_me AND v.taken_at > now() - interval '1 day' THEN RETURN '{"status": "Tell.taken"}'; END IF;
  IF char_length(v_body) > 2000 THEN RETURN '{"status": "Tell.long"}'; END IF;
  IF char_length(v_body) < 5 AND (v_body <> '' OR NOT coalesce(p_done, false)) THEN RETURN '{"status": "Tell.short"}'; END IF;
  IF v_body <> '' THEN
    INSERT INTO tell_us_line_table (tell_id, team, written_by, body) VALUES (p_tell, true, v_me, v_body) RETURNING line_id INTO v_line;
    PERFORM _notify(v.users_id, 'team_answer', 'tell:' || v_line, jsonb_build_object('tell', p_tell));
  END IF;
  UPDATE tell_us_table SET state = CASE WHEN p_done THEN 'done' ELSE 'open' END, taken_by = v_me, taken_at = coalesce(CASE WHEN v.taken_by = v_me THEN v.taken_at END, now()), last_at = now() WHERE tell_id = p_tell;
  RETURN '{"status": "Tell.ok"}';
END $$;

REVOKE ALL ON FUNCTION public.tell_us(text, text, text, text, text, text, text, text), public.tell_us_more(uuid, text), public.tell_us_mine(jsonb), public.tell_desk(text, jsonb), public.tell_take(uuid, boolean), public.tell_answer(uuid, text, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tell_us(text, text, text, text, text, text, text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tell_us_more(uuid, text), public.tell_us_mine(jsonb), public.tell_desk(text, jsonb), public.tell_take(uuid, boolean), public.tell_answer(uuid, text, boolean) TO authenticated;
SELECT cron.schedule('tell-us-marks', '35 3 * * *', $c$UPDATE public.tell_us_table SET mark = NULL WHERE mark IS NOT NULL AND created_at < now() - interval '7 days'$c$);
COMMIT;
