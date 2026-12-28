-- _help_01_centre: Academix's own help centre (ACADEMIX_PLAN XII.1 row 13; owner, 28 Dec 2026: "a proper enterprise help system ...
-- that connects to the user's account, and agents there, like fintechs have"). People write from Help, a payment or an error page; an agent
-- answers in a live chat; every message has a number. With the answers people can search, and the state of the service.
--   * Nothing written is changed or deleted: each message is a line, from the person or from the team. A note is a team line only the team sees.
--   * Agents are chosen by an administrator. They answer; they move no money. They see a person's account facts only for a message they have
--     taken, email and phone partly hidden, the balance only for administrators, and every look is written down.
--   * Pictures (receipts) are private: the person, and the team in that message. Live updates say only "something new"; the words are read with a check.
--   * Visitors may write too, with an email if they want an answer.
-- Rollback: _help_01_centre.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
CREATE TABLE IF NOT EXISTS public.tell_us_table (
  tell_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tell_no     bigint GENERATED ALWAYS AS IDENTITY (START WITH 1001) UNIQUE,     -- the number people quote
  users_id    uuid REFERENCES public.users_table(users_id) ON DELETE CASCADE,   -- NULL: a visitor
  reply_email text CHECK (char_length(reply_email) <= 200),
  kind        text NOT NULL CHECK (kind IN ('broken', 'money', 'question', 'idea')),
  place       text NOT NULL DEFAULT '',                    -- the page they were on, no ids
  about       uuid,                                        -- the payment it is about, only ever their own
  device      text NOT NULL DEFAULT '',                    -- app, version and phone, to find the fault
  locale      text NOT NULL DEFAULT 'en',
  mark        text,                                        -- a visitor's address, one way and per day; blanked after a week
  state       text NOT NULL DEFAULT 'open' CHECK (state IN ('open', 'asked', 'done')),   -- waits for the team, for the person, settled
  taken_by    uuid REFERENCES public.users_table(users_id) ON DELETE SET NULL,
  taken_at    timestamptz,
  seen_at     timestamptz NOT NULL DEFAULT now(),          -- when the person last read it
  stars       smallint CHECK (stars BETWEEN 1 AND 5),
  created_at  timestamptz NOT NULL DEFAULT now(),
  waits_at    timestamptz NOT NULL DEFAULT now(),          -- since when it waits for the team: writing again never loses a place
  last_at     timestamptz NOT NULL DEFAULT now(),
  CHECK (users_id IS NOT NULL OR about IS NULL)
);
CREATE INDEX IF NOT EXISTS tell_us_open_idx ON public.tell_us_table (waits_at, tell_id) WHERE state = 'open';
CREATE INDEX IF NOT EXISTS tell_us_state_idx ON public.tell_us_table (state, last_at DESC, tell_id DESC);
CREATE INDEX IF NOT EXISTS tell_us_mine_idx ON public.tell_us_table (users_id, last_at DESC, tell_id DESC);
CREATE INDEX IF NOT EXISTS tell_us_mark_idx ON public.tell_us_table (mark) WHERE mark IS NOT NULL;
CREATE INDEX IF NOT EXISTS tell_us_taken_idx ON public.tell_us_table (taken_by, last_at DESC, tell_id DESC);
CREATE INDEX IF NOT EXISTS tell_us_new_idx ON public.tell_us_table (created_at);
CREATE TABLE IF NOT EXISTS public.tell_us_line_table (
  line_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tell_id    uuid NOT NULL REFERENCES public.tell_us_table(tell_id) ON DELETE CASCADE,
  team       boolean NOT NULL,
  note       boolean NOT NULL DEFAULT false,
  written_by uuid REFERENCES public.users_table(users_id) ON DELETE SET NULL,
  body       text NOT NULL DEFAULT '' CHECK (char_length(body) <= 2000),
  picture    text UNIQUE,                                  -- its name in the private `help` store
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (body <> '' OR picture IS NOT NULL), CHECK (team OR NOT note)
);
CREATE INDEX IF NOT EXISTS tell_us_line_idx ON public.tell_us_line_table (tell_id, line_id);
CREATE INDEX IF NOT EXISTS tell_us_line_by_idx ON public.tell_us_line_table (written_by, created_at);
CREATE TABLE IF NOT EXISTS public.help_agent_table (
  users_id   uuid PRIMARY KEY REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  shown_name text NOT NULL CHECK (char_length(shown_name) BETWEEN 2 AND 30),
  active     boolean NOT NULL DEFAULT true,
  on_duty    boolean NOT NULL DEFAULT false,
  seen_at    timestamptz,
  added_by   uuid REFERENCES public.users_table(users_id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS help_agent_added_idx ON public.help_agent_table (added_by);
-- Who looked at whose account, and for which message. Only added to.
CREATE TABLE IF NOT EXISTS public.help_look_table (
  look_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, agent_id uuid NOT NULL, users_id uuid NOT NULL, tell_id uuid NOT NULL, looked_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS help_look_who_idx ON public.help_look_table (users_id, looked_at DESC);
CREATE TABLE IF NOT EXISTS public.help_status_table (
  status_id  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  level      text NOT NULL CHECK (level IN ('slow', 'down')),
  words      jsonb NOT NULL,                               -- {"en": ..., "fr": ...}
  started_at timestamptz NOT NULL DEFAULT now(), ended_at timestamptz,
  said_by    uuid REFERENCES public.users_table(users_id) ON DELETE SET NULL
);
CREATE INDEX IF NOT EXISTS help_status_by_idx ON public.help_status_table (said_by);
CREATE TABLE IF NOT EXISTS public.help_article_table (
  slug text PRIMARY KEY CHECK (slug ~ '^[a-z0-9-]{3,60}$'), topic text NOT NULL CHECK (topic IN ('money', 'play', 'account', 'share')),
  goes text NOT NULL DEFAULT '', rank int NOT NULL, title jsonb NOT NULL, body jsonb NOT NULL, live boolean NOT NULL DEFAULT true, updated_at timestamptz NOT NULL DEFAULT now()
);
-- The desk's live channel has a name nobody can guess.
CREATE TABLE IF NOT EXISTS public.help_key_table (one boolean PRIMARY KEY DEFAULT true CHECK (one), topic text NOT NULL DEFAULT 'help-desk:' || gen_random_uuid());
INSERT INTO public.help_key_table DEFAULT VALUES ON CONFLICT DO NOTHING;
DO $$ DECLARE t text; BEGIN FOREACH t IN ARRAY ARRAY['tell_us_table', 'tell_us_line_table', 'help_agent_table', 'help_look_table', 'help_status_table', 'help_article_table', 'help_key_table'] LOOP
  EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY; REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated;', t, t); END LOOP; END $$;

ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
 ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset', 'team_answer', 'desk_waiting'));

CREATE OR REPLACE FUNCTION public._is_help_agent(p_user uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT p_user IS NOT NULL AND (EXISTS (SELECT 1 FROM help_agent_table WHERE users_id = p_user AND active) OR _is_examiner(p_user)) $$;
CREATE OR REPLACE FUNCTION public._help_name(p_user uuid) RETURNS text LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT coalesce((SELECT shown_name FROM help_agent_table WHERE users_id = p_user), (SELECT split_part(btrim(users_names), ' ', 1) FROM users_table WHERE users_id = p_user), 'Academix') $$;
CREATE OR REPLACE FUNCTION public._help_nudge(p_topic text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN PERFORM realtime.send('{}'::jsonb, 'new', p_topic, false); EXCEPTION WHEN OTHERS THEN NULL; END $$;
/* A message now waits for the team: the open desks hear it, and the agents on duty (or, with none, all of them; or the administrators) are told once an hour. */
CREATE OR REPLACE FUNCTION public._help_call(p_tell uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v uuid; v_once text := 'desk:' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24');
BEGIN
  PERFORM _help_nudge('tell:' || p_tell); PERFORM _help_nudge((SELECT topic FROM help_key_table));
  FOR v IN SELECT users_id FROM help_agent_table WHERE active AND (on_duty OR NOT EXISTS (SELECT 1 FROM help_agent_table WHERE active AND on_duty)) LOOP PERFORM _notify(v, 'desk_waiting', v_once, '{}'); END LOOP;
  IF NOT EXISTS (SELECT 1 FROM help_agent_table WHERE active) THEN
    FOR v IN SELECT users_id FROM users_table u JOIN roles_table r USING (roles_id) WHERE r.roles_checker = 'Roles.administrator' LIMIT 20 LOOP PERFORM _notify(v, 'desk_waiting', v_once, '{}'); END LOOP;
  END IF;
END $$;
/* Lines as the person sees them, or as the team does (with notes). */
CREATE OR REPLACE FUNCTION public._tell_line(l public.tell_us_line_table, p_team boolean) RETURNS jsonb LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT jsonb_build_object('id', l.line_id, 'team', l.team, 'body', l.body, 'picture', l.picture, 'at', l.created_at, 'name', CASE WHEN l.team THEN _help_name(l.written_by) END)
      || CASE WHEN l.team THEN jsonb_build_object('image', (SELECT users_image FROM users_table WHERE users_id = l.written_by)) ELSE '{}' END
      || CASE WHEN p_team THEN jsonb_build_object('note', l.note) ELSE '{}' END $$;
CREATE OR REPLACE FUNCTION public._tell_last(p_tell uuid, p_team boolean) RETURNS jsonb LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT _tell_line(l, p_team) FROM tell_us_line_table l WHERE tell_id = p_tell AND (p_team OR NOT note) ORDER BY line_id DESC LIMIT 1 $$;
CREATE OR REPLACE FUNCTION public._tell_new(v public.tell_us_table) RETURNS boolean LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT EXISTS (SELECT 1 FROM tell_us_line_table l WHERE l.tell_id = v.tell_id AND l.team AND NOT l.note AND l.created_at > v.seen_at) $$;

-- Pictures: a private store, one folder each, only ever added to.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types) VALUES ('help', 'help', false, 3145728, ARRAY['image/jpeg', 'image/webp', 'image/png'])
ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = 3145728, allowed_mime_types = EXCLUDED.allowed_mime_types;
CREATE OR REPLACE FUNCTION public.help_picture_room() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT count(*) < 40 FROM storage.objects o WHERE o.bucket_id = 'help' AND o.name ~>=~ (auth.uid()::text || '/') AND o.name ~<~ (auth.uid()::text || '0') AND o.created_at > now() - interval '1 day' $$;
CREATE OR REPLACE FUNCTION public.help_picture_ok(p_name text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT auth.uid() IS NOT NULL AND (split_part(p_name, '/', 1) = auth.uid()::text OR EXISTS (SELECT 1 FROM tell_us_line_table l JOIN tell_us_table t USING (tell_id)
    WHERE l.picture = p_name AND ((t.users_id = auth.uid() AND NOT l.note) OR _is_help_agent(auth.uid())))) $$;
DROP POLICY IF EXISTS help_add ON storage.objects;
CREATE POLICY help_add ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'help' AND name ~ ('^' || (SELECT auth.uid())::text || '/[0-9a-f-]{36}[.](jpg|webp|png)$') AND (SELECT public.help_picture_room()));
DROP POLICY IF EXISTS help_see ON storage.objects;
CREATE POLICY help_see ON storage.objects FOR SELECT TO authenticated USING (bucket_id = 'help' AND public.help_picture_ok(name));
/* What may be sent: words up to 2,000 letters, or a picture of theirs not used before. NULL is fine; otherwise the reason. */
CREATE OR REPLACE FUNCTION public._tell_wrong(p_body text, p_picture text, p_me uuid, p_min int DEFAULT 1) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT CASE WHEN char_length(p_body) > 2000 THEN 'Tell.long'
    WHEN p_picture IS NOT NULL AND (p_me IS NULL OR split_part(p_picture, '/', 1) <> p_me::text OR NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'help' AND name = p_picture)
      OR EXISTS (SELECT 1 FROM tell_us_line_table WHERE picture = p_picture)) THEN 'Tell.picture'
    WHEN char_length(p_body) < p_min AND p_picture IS NULL THEN 'Tell.short' END $$;

/* A new message. An account: 10 a day. A visitor: 5 a day from one address, 500 a day in all. */
CREATE OR REPLACE FUNCTION public.tell_us(p_kind text, p_body text, p_place text DEFAULT '', p_about text DEFAULT NULL, p_device text DEFAULT '', p_locale text DEFAULT 'en', p_email text DEFAULT NULL, p_app text DEFAULT 'web', p_picture text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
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
END $$;

/* Another line on a message of mine: it waits for the team again. */
CREATE OR REPLACE FUNCTION public.tell_us_more(p_tell uuid, p_body text, p_picture text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v tell_us_table; v_body text := btrim(coalesce(p_body, '')); v_wrong text := _tell_wrong(v_body, p_picture, v_me);
BEGIN
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell AND users_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v_wrong IS NOT NULL THEN RETURN jsonb_build_object('status', v_wrong); END IF;
  IF (SELECT count(*) FROM tell_us_line_table WHERE written_by = v_me AND NOT team AND created_at > now() - interval '1 day') >= 200 THEN RETURN '{"status": "Tell.too_many"}'; END IF;
  INSERT INTO tell_us_line_table (tell_id, team, written_by, body, picture) VALUES (p_tell, false, v_me, v_body, p_picture);
  UPDATE tell_us_table SET state = 'open', waits_at = CASE WHEN v.state = 'open' THEN v.waits_at ELSE now() END, last_at = now(), seen_at = now() WHERE tell_id = p_tell;
  PERFORM _help_call(p_tell);
  RETURN jsonb_build_object('status', 'Tell.sent', 'id', p_tell);
END $$;

/* "It is sorted", or stars for how it went. Only on a message of mine; the stars once it is settled. */
CREATE OR REPLACE FUNCTION public.tell_us_sorted(p_tell uuid, p_stars int DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v tell_us_table;
BEGIN
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell AND users_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF p_stars IS NULL THEN UPDATE tell_us_table SET state = 'done' WHERE tell_id = p_tell;
  ELSIF v.state <> 'done' OR p_stars NOT BETWEEN 1 AND 5 THEN RETURN '{"status": "Tell.bad"}';
  ELSE UPDATE tell_us_table SET stars = p_stars WHERE tell_id = p_tell; END IF;
  PERFORM _help_nudge((SELECT topic FROM help_key_table));
  RETURN '{"status": "Tell.ok"}';
END $$;

/* My messages, newest first, 20 at a time: the last line of each, and whether it is new. */
CREATE OR REPLACE FUNCTION public.tell_us_mine(p_after jsonb DEFAULT NULL) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  WITH page AS (SELECT t AS v, t.last_at, t.tell_id FROM tell_us_table t WHERE users_id = auth.uid()
      AND (p_after IS NULL OR (last_at, tell_id) < ((p_after ->> 'at')::timestamptz, (p_after ->> 'id')::uuid)) ORDER BY last_at DESC, tell_id DESC LIMIT 21),
  shown AS (SELECT * FROM page ORDER BY last_at DESC, tell_id DESC LIMIT 20)
  SELECT jsonb_build_object('items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', tell_id, 'no', (v).tell_no, 'kind', (v).kind, 'state', (v).state, 'at', last_at, 'new', _tell_new(v), 'last', _tell_last(tell_id, false)) ORDER BY last_at DESC, tell_id DESC) FROM shown), '[]'),
    'next', CASE WHEN (SELECT count(*) FROM page) > 20 THEN (SELECT jsonb_build_object('at', last_at, 'id', tell_id) FROM shown ORDER BY last_at, tell_id LIMIT 1) END) $$;

/* One message with its last 40 lines (older ones before `p_before`), for the person or an agent. The person opening it has read it. */
CREATE OR REPLACE FUNCTION public.tell_thread(p_tell uuid, p_before bigint DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v tell_us_table; v_mine boolean; v_lines jsonb;
BEGIN
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell;
  v_mine := coalesce(v.users_id = v_me, false);
  IF v.tell_id IS NULL OR NOT (v_mine OR _is_help_agent(v_me)) THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v_mine AND _tell_new(v) THEN UPDATE tell_us_table SET seen_at = now() WHERE tell_id = p_tell; END IF;
  SELECT jsonb_agg(_tell_line(l, NOT v_mine) ORDER BY l.line_id) INTO v_lines FROM (SELECT * FROM tell_us_line_table WHERE tell_id = p_tell AND (NOT v_mine OR NOT note) AND (p_before IS NULL OR line_id < p_before) ORDER BY line_id DESC LIMIT 41) l;
  v_lines := coalesce(v_lines, '[]');
  RETURN jsonb_build_object('status', 'Tell.ok', 'id', v.tell_id, 'no', v.tell_no, 'kind', v.kind, 'state', v.state, 'stars', v.stars, 'at', v.last_at, 'mine', v_mine,
      'more', jsonb_array_length(v_lines) > 40, 'lines', CASE WHEN jsonb_array_length(v_lines) > 40 THEN v_lines - 0 ELSE v_lines END,
      'agent', (SELECT jsonb_build_object('name', _help_name(u.users_id), 'image', u.users_image, 'on', coalesce(a.on_duty AND a.seen_at > now() - interval '15 minutes', false), 'me', u.users_id = v_me) FROM users_table u LEFT JOIN help_agent_table a USING (users_id) WHERE u.users_id = v.taken_by),
      'payment', (SELECT jsonb_build_object('id', t.transaction_id, 'type', t.transaction_type, 'reference', t.transaction_sender_reference, 'coins', CASE WHEN t.transaction_type = 'TransactionType.top_up' THEN t.transaction_receiver_amount ELSE abs(t.transaction_sender_amount) END, 'sender', t.transaction_sender_status, 'receiver', t.transaction_receiver_status, 'at', t.transaction_created_at) FROM transaction_table t WHERE t.transaction_id = v.about))
    || CASE WHEN v_mine THEN '{}' ELSE jsonb_build_object('place', v.place, 'device', v.device, 'locale', v.locale, 'email', v.reply_email, 'since', v.created_at,
      'from', (SELECT jsonb_build_object('name', u.users_names, 'username', u.users_username, 'image', u.users_image) FROM users_table u WHERE u.users_id = v.users_id)) END;
END $$;

/* The team's list. open: who has waited longest first. mine: what I took and is not settled. done: the newest first. `p_find`: a number or a username, in all of them. */
CREATE OR REPLACE FUNCTION public.tell_desk(p_state text DEFAULT 'open', p_after jsonb DEFAULT NULL, p_find text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v_items jsonb; v_at timestamptz := (p_after ->> 'at')::timestamptz; v_id uuid := (p_after ->> 'id')::uuid; v_ids uuid[]; v_find text := lower(btrim(coalesce(p_find, ''), ' #@')); v_more boolean;
BEGIN
  IF NOT _is_help_agent(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  IF v_find <> '' THEN
    v_ids := ARRAY(SELECT tell_id FROM tell_us_table WHERE (v_find ~ '^\d{1,15}$' AND tell_no = v_find::bigint) OR users_id = (SELECT users_id FROM users_table WHERE lower(users_username) = v_find LIMIT 1) ORDER BY last_at DESC, tell_id DESC LIMIT 30);
  ELSIF p_state = 'done' THEN
    v_ids := ARRAY(SELECT tell_id FROM tell_us_table WHERE state = 'done' AND (p_after IS NULL OR (last_at, tell_id) < (v_at, v_id)) ORDER BY last_at DESC, tell_id DESC LIMIT 31);
  ELSIF p_state = 'mine' THEN
    v_ids := ARRAY(SELECT tell_id FROM tell_us_table WHERE taken_by = v_me AND state <> 'done' AND (p_after IS NULL OR (last_at, tell_id) < (v_at, v_id)) ORDER BY last_at DESC, tell_id DESC LIMIT 31);
  ELSE
    v_ids := ARRAY(SELECT tell_id FROM tell_us_table WHERE state = 'open' AND (p_after IS NULL OR (waits_at, tell_id) > (v_at, v_id)) ORDER BY waits_at, tell_id LIMIT 31);
  END IF;
  v_more := cardinality(v_ids) > 30; v_ids := v_ids[1:30];
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', p.tell_id, 'no', p.tell_no, 'kind', p.kind, 'state', p.state, 'at', p.last_at, 'waits', p.waits_at, 'locale', p.locale, 'stars', p.stars, 'last', _tell_last(p.tell_id, true),
      'from', CASE WHEN u.users_id IS NOT NULL THEN jsonb_build_object('name', u.users_names, 'username', u.users_username, 'image', u.users_image) END,
      'taken', CASE WHEN p.taken_by IS NOT NULL THEN jsonb_build_object('name', _help_name(p.taken_by), 'at', p.taken_at, 'me', p.taken_by = v_me) END) ORDER BY x.n), '[]')
    INTO v_items FROM unnest(v_ids) WITH ORDINALITY x(id, n) JOIN tell_us_table p ON p.tell_id = x.id LEFT JOIN users_table u ON u.users_id = p.users_id;
  RETURN jsonb_build_object('status', 'Tell.ok', 'waiting', (SELECT count(*) FROM tell_us_table WHERE state = 'open'), 'mine', (SELECT count(*) FROM tell_us_table WHERE taken_by = v_me AND state <> 'done'),
    'live', (SELECT topic FROM help_key_table), 'items', v_items,
    'next', CASE WHEN v_more THEN (SELECT jsonb_build_object('at', CASE WHEN p_state IN ('done', 'mine') THEN last_at ELSE waits_at END, 'id', tell_id) FROM tell_us_table WHERE tell_id = v_ids[30]) END);
END $$;

/* "I'll take it", so two people don't answer the same one; give it back; or pass it to another agent. Somebody else's stays theirs for a day, except for an administrator. */
CREATE OR REPLACE FUNCTION public.tell_take(p_tell uuid, p_on boolean DEFAULT true, p_to uuid DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v tell_us_table;
BEGIN
  IF NOT _is_help_agent(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  IF p_to IS NOT NULL AND NOT _is_help_agent(p_to) THEN RETURN '{"status": "Tell.bad"}'; END IF;
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v.taken_by <> v_me AND v.taken_at > now() - interval '1 day' AND NOT _is_examiner(v_me) THEN RETURN '{"status": "Tell.taken"}'; END IF;
  UPDATE tell_us_table SET taken_by = CASE WHEN p_on THEN coalesce(p_to, v_me) END, taken_at = CASE WHEN p_on THEN now() END WHERE tell_id = p_tell;
  IF p_to <> v_me THEN PERFORM _notify(p_to, 'desk_waiting', 'desk:' || p_tell || extract(epoch FROM now())::bigint, '{}'); END IF;
  PERFORM _help_nudge('tell:' || p_tell); PERFORM _help_nudge((SELECT topic FROM help_key_table));
  RETURN '{"status": "Tell.ok"}';
END $$;

/* An answer (it then waits for the person), whether that settles it, or a note only the team sees. No words is allowed only to settle. */
CREATE OR REPLACE FUNCTION public.tell_answer(p_tell uuid, p_body text, p_done boolean DEFAULT false, p_picture text DEFAULT NULL, p_note boolean DEFAULT false) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v tell_us_table; v_body text := btrim(coalesce(p_body, '')); v_wrong text := _tell_wrong(v_body, p_picture, v_me); v_empty boolean := v_body = '' AND p_picture IS NULL;
BEGIN
  IF NOT _is_help_agent(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v.taken_by <> v_me AND v.taken_at > now() - interval '1 day' AND NOT p_note THEN RETURN '{"status": "Tell.taken"}'; END IF;
  IF v_wrong IS NOT NULL AND NOT (v_empty AND p_done) THEN RETURN jsonb_build_object('status', v_wrong); END IF;
  IF NOT v_empty THEN
    INSERT INTO tell_us_line_table (tell_id, team, note, written_by, body, picture) VALUES (p_tell, true, p_note, v_me, v_body, p_picture);
    -- One notification until they have read it, not one for each line.
    IF NOT p_note THEN PERFORM _notify(v.users_id, 'team_answer', 'tell:' || p_tell || ':' || extract(epoch FROM v.seen_at)::bigint, jsonb_build_object('tell', p_tell, 'no', v.tell_no)); END IF;
  END IF;
  IF NOT p_note THEN UPDATE tell_us_table SET state = CASE WHEN p_done THEN 'done' ELSE 'asked' END, taken_by = v_me, taken_at = now(), last_at = now() WHERE tell_id = p_tell; END IF;
  PERFORM _help_nudge('tell:' || p_tell); PERFORM _help_nudge((SELECT topic FROM help_key_table));
  RETURN '{"status": "Tell.ok"}';
END $$;

/* The account behind a message I have taken. Email and phone partly hidden, the balance only for an administrator. Each look is written down. */
CREATE OR REPLACE FUNCTION public.help_person(p_tell uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v_me uuid := auth.uid(); v tell_us_table; u users_table;
BEGIN
  IF NOT _is_help_agent(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell;
  IF v.users_id IS NULL THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v.taken_by IS DISTINCT FROM v_me THEN RETURN '{"status": "Tell.take_first"}'; END IF;
  SELECT * INTO u FROM users_table WHERE users_id = v.users_id;
  INSERT INTO help_look_table (agent_id, users_id, tell_id) VALUES (v_me, v.users_id, p_tell);
  RETURN jsonb_build_object('status', 'Tell.ok', 'name', u.users_names, 'username', u.users_username, 'image', u.users_image, 'verified', u.users_verified, 'joined', u.users_created_at,
    'email', regexp_replace(u.users_email, '^(.{1,2})[^@]*', '\1***'), 'phone', CASE WHEN char_length(u.users_phone) > 6 THEN '*** ' || right(u.users_phone, 4) END,
    'country', (SELECT country_identity FROM country_table c WHERE c.country_id = u.country_id), 'role', (SELECT roles_identity FROM roles_table r WHERE r.roles_id = u.roles_id),
    'told', (SELECT count(*) FROM tell_us_table WHERE users_id = u.users_id),
    'balance', CASE WHEN _is_examiner(v_me) THEN (SELECT users_balance_amount FROM personal.users_balance_table b WHERE b.users_id = u.users_id LIMIT 1) END,
    'payments', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', x.transaction_id, 'type', x.transaction_type, 'reference', x.transaction_sender_reference, 'coins', CASE WHEN x.transaction_type = 'TransactionType.top_up' THEN x.transaction_receiver_amount ELSE abs(x.transaction_sender_amount) END, 'sender', x.transaction_sender_status, 'receiver', x.transaction_receiver_status, 'at', x.transaction_created_at) ORDER BY x.sort_created_id DESC), '[]')
       FROM (SELECT t.* FROM transaction_table t WHERE t.payment_profile_sender_id IN (SELECT payment_profile_id FROM payment_profile_table WHERE users_id = u.users_id) OR t.payment_profile_receiver_id IN (SELECT payment_profile_id FROM payment_profile_table WHERE users_id = u.users_id) ORDER BY t.sort_created_id DESC LIMIT 5) x));
END $$;

/* What everyone sees the same (kept near the visitor): the answers, the state of the service, the team's faces, how long an answer takes. */
CREATE OR REPLACE FUNCTION public.help_public(p_locale text DEFAULT 'en') RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT jsonb_build_object(
    'articles', (SELECT coalesce(jsonb_agg(jsonb_build_object('slug', slug, 'topic', topic, 'goes', goes, 'title', coalesce(title ->> p_locale, title ->> 'en'), 'body', coalesce(body ->> p_locale, body ->> 'en')) ORDER BY rank), '[]') FROM help_article_table WHERE live),
    'status', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', status_id, 'level', level, 'words', coalesce(words ->> p_locale, words ->> 'en'), 'at', started_at, 'ended', ended_at) ORDER BY ended_at DESC NULLS FIRST, started_at DESC), '[]') FROM help_status_table WHERE ended_at IS NULL OR ended_at > now() - interval '1 day'),
    'team', (SELECT coalesce(jsonb_agg(jsonb_build_object('name', shown_name, 'image', users_image, 'on', here)), '[]') FROM (SELECT a.shown_name, u.users_image, coalesce(a.on_duty AND a.seen_at > now() - interval '15 minutes', false) AS here FROM help_agent_table a JOIN users_table u USING (users_id) WHERE a.active ORDER BY 3 DESC, a.seen_at DESC NULLS LAST LIMIT 4) f),
    'minutes', (SELECT CASE WHEN count(*) >= 5 THEN ceil(percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM first - created_at)) / 60) END
       FROM (SELECT t.created_at, (SELECT min(l.created_at) FROM tell_us_line_table l WHERE l.tell_id = t.tell_id AND l.team AND NOT l.note) AS first FROM tell_us_table t WHERE t.created_at > now() - interval '30 days' AND t.users_id IS NOT NULL ORDER BY t.created_at DESC LIMIT 500) w WHERE first IS NOT NULL)) $$;
/* What only I see: my last message, how many have something new, and whether I answer for the team. */
CREATE OR REPLACE FUNCTION public.help_me() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT jsonb_build_object('new', (SELECT count(*) FROM tell_us_table t WHERE users_id = auth.uid() AND _tell_new(t)), 'last', tell_us_mine() -> 'items' -> 0,
    'agent', _is_help_agent(auth.uid()), 'admin', _is_examiner(auth.uid()), 'duty', coalesce((SELECT on_duty FROM help_agent_table WHERE users_id = auth.uid() AND active), false),
    'listed', EXISTS (SELECT 1 FROM help_agent_table WHERE users_id = auth.uid() AND active), 'waiting', CASE WHEN _is_help_agent(auth.uid()) THEN (SELECT count(*) FROM tell_us_table WHERE state = 'open') END) $$;
/* On or off duty; asked with nothing, "I am still here" (the desk says so when it is opened or used). */
CREATE OR REPLACE FUNCTION public.help_duty(p_on boolean DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  UPDATE help_agent_table SET on_duty = coalesce(p_on, on_duty), seen_at = now() WHERE users_id = auth.uid() AND active;
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Tell.ok' ELSE 'Tell.not_allowed' END);
END $$;
/* The team: agents see the names to pass a message to; an administrator also how each is doing over 30 days. */
CREATE OR REPLACE FUNCTION public.help_agents() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT CASE WHEN NOT _is_help_agent(auth.uid()) THEN '{"status": "Tell.not_allowed"}'::jsonb ELSE jsonb_build_object('status', 'Tell.ok', 'admin', _is_examiner(auth.uid()), 'items', (SELECT coalesce(jsonb_agg(
    jsonb_build_object('id', a.users_id, 'name', a.shown_name, 'username', u.users_username, 'image', u.users_image, 'on', a.on_duty AND a.seen_at > now() - interval '15 minutes', 'me', a.users_id = auth.uid())
    || CASE WHEN _is_examiner(auth.uid()) THEN (SELECT jsonb_build_object('settled', count(*) FILTER (WHERE state = 'done'), 'holds', count(*) FILTER (WHERE state <> 'done'), 'stars', round(avg(stars), 1)) FROM tell_us_table t WHERE t.taken_by = a.users_id AND t.last_at > now() - interval '30 days') ELSE '{}' END ORDER BY a.shown_name), '[]')
    FROM help_agent_table a JOIN users_table u USING (users_id) WHERE a.active)) END $$;
CREATE OR REPLACE FUNCTION public.help_agent_save(p_username text, p_name text DEFAULT NULL, p_active boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE v uuid; v_name text;
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT users_id, coalesce(nullif(btrim(p_name), ''), split_part(btrim(users_names), ' ', 1)) INTO v, v_name FROM users_table WHERE lower(users_username) = lower(btrim(p_username, ' @'));
  IF v IS NULL THEN RETURN '{"status": "Tell.no_person"}'; END IF;
  IF char_length(v_name) NOT BETWEEN 2 AND 30 THEN RETURN '{"status": "Tell.short"}'; END IF;
  INSERT INTO help_agent_table (users_id, shown_name, active, added_by) VALUES (v, v_name, p_active, auth.uid())
  ON CONFLICT (users_id) DO UPDATE SET shown_name = CASE WHEN nullif(btrim(p_name), '') IS NULL THEN help_agent_table.shown_name ELSE excluded.shown_name END, active = excluded.active, on_duty = help_agent_table.on_duty AND excluded.active;
  -- Someone who leaves holds nothing: their messages wait for the team again.
  IF NOT p_active THEN UPDATE tell_us_table SET taken_by = NULL, taken_at = NULL WHERE taken_by = v AND state <> 'done'; END IF;
  RETURN jsonb_build_object('status', 'Tell.ok', 'id', v, 'name', v_name);
END $$;
/* Say that something is slow or down, in both languages; or, with its id, that it is over. */
CREATE OR REPLACE FUNCTION public.help_status_save(p_level text, p_en text DEFAULT '', p_fr text DEFAULT '', p_id bigint DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  IF p_id IS NOT NULL THEN UPDATE help_status_table SET ended_at = now() WHERE status_id = p_id AND ended_at IS NULL; RETURN '{"status": "Tell.ok"}'; END IF;
  IF p_level IS NULL OR p_level NOT IN ('slow', 'down') THEN RETURN '{"status": "Tell.bad"}'; END IF;
  IF char_length(btrim(p_en)) NOT BETWEEN 5 AND 160 OR char_length(btrim(p_fr)) NOT BETWEEN 5 AND 160 THEN RETURN '{"status": "Tell.short"}'; END IF;
  INSERT INTO help_status_table (level, words, said_by) VALUES (p_level, jsonb_build_object('en', btrim(p_en), 'fr', btrim(p_fr)), auth.uid());
  RETURN '{"status": "Tell.ok"}';
END $$;

INSERT INTO public.help_article_table (slug, topic, goes, rank, title, body) VALUES
('coins-not-here', 'money', 'payment', 1, '{"en": "I paid, but my coins are not here", "fr": "J’ai payé, mais mes pièces ne sont pas là"}', '{"en": "Most bank transfers arrive in a few minutes. Some banks take longer.\n1. Open Payment and tap the payment.\n2. Tap Check now.\nIf it says it did not go through, no coins were added. Tap \"Something wrong with this payment?\" there and we will look at it with you.", "fr": "La plupart des virements arrivent en quelques minutes. Certaines banques sont plus lentes.\n1. Ouvrez Paiement et touchez le paiement.\n2. Touchez Vérifier.\nS’il est écrit qu’il n’a pas abouti, aucune pièce n’a été ajoutée. Touchez « Un problème avec ce paiement ? » et nous regarderons avec vous."}'),
('withdraw-how', 'money', 'payment', 2, '{"en": "How do I withdraw my money?", "fr": "Comment retirer mon argent ?"}', '{"en": "1. Open Payment and tap Withdraw.\n2. Choose the bank account. It must be in your own name.\n3. Type the amount. You see the fee and what arrives before you agree.\n4. Enter your PIN.", "fr": "1. Ouvrez Paiement et touchez Retirer.\n2. Choisissez le compte bancaire. Il doit être à votre nom.\n3. Tapez le montant. Vous voyez les frais et ce qui arrive avant d’accepter.\n4. Entrez votre code PIN."}'),
('withdraw-late', 'money', 'payment', 3, '{"en": "My withdrawal has not arrived", "fr": "Mon retrait n’est pas arrivé"}', '{"en": "Open Payment and tap the withdrawal to see where it is. If the bank refused it, your coins are already back in your balance and you can try again.\nIf it still says processing the next day, write to us from that payment.", "fr": "Ouvrez Paiement et touchez le retrait pour voir où il en est. Si la banque l’a refusé, vos pièces sont déjà revenues et vous pouvez réessayer.\nS’il est encore en cours le lendemain, écrivez-nous depuis ce paiement."}'),
('withdraw-cannot', 'money', 'payment', 4, '{"en": "Why can’t I withdraw?", "fr": "Pourquoi je ne peux pas retirer ?"}', '{"en": "These are the usual reasons:\n- You reset your PIN less than 24 hours ago. This wait protects your money.\n- The coins are play credit, which is for playing and cannot be withdrawn.\n- The bank account is not in your name.\n- You are under 18.", "fr": "Les raisons habituelles :\n- Vous avez changé votre code PIN il y a moins de 24 heures. Cette attente protège votre argent.\n- Ces pièces sont du crédit de jeu : il sert à jouer et ne se retire pas.\n- Le compte bancaire n’est pas à votre nom.\n- Vous avez moins de 18 ans."}'),
('play-credit', 'money', 'credit', 5, '{"en": "What is play credit?", "fr": "Qu’est-ce que le crédit de jeu ?"}', '{"en": "Play credit pays for games. It is used first, before your own coins. You cannot withdraw it, but what you win with it is real money.\nEach credit shows the day it ends.", "fr": "Le crédit de jeu paie les parties. Il est utilisé en premier, avant vos propres pièces. Il ne se retire pas, mais ce que vous gagnez avec est de l’argent réel.\nChaque crédit indique le jour où il se termine."}'),
('how-paid-game', 'play', 'quiz', 6, '{"en": "How does a paid game work?", "fr": "Comment marche une partie payante ?"}', '{"en": "You choose a game and pay to enter. The entry is held when you join and taken when the game starts.\nWhen the game is full it starts in a few seconds. Everyone gets the same questions, one at a time, with the same time to answer.", "fr": "Vous choisissez une partie et payez l’entrée. Elle est réservée quand vous entrez et prise quand la partie commence.\nQuand la partie est complète, elle commence en quelques secondes. Tout le monde a les mêmes questions, une par une, avec le même temps."}'),
('too-few-players', 'play', 'quiz', 7, '{"en": "What if too few people join?", "fr": "Et s’il n’y a pas assez de joueurs ?"}', '{"en": "The game is cancelled and your entry comes back in full, by itself. We tell you in your notifications.", "fr": "La partie est annulée et votre entrée vous est rendue en entier, toute seule. Nous vous prévenons dans vos notifications."}'),
('how-ranked', 'play', 'quiz', 8, '{"en": "How is the winner decided?", "fr": "Comment le gagnant est-il choisi ?"}', '{"en": "The most right answers wins. If two people have the same, the one who answered faster is ahead. Our server keeps the time, so a slow phone clock changes nothing.", "fr": "Celui qui a le plus de bonnes réponses gagne. À égalité, le plus rapide passe devant. Notre serveur mesure le temps : l’horloge du téléphone ne change rien."}'),
('prize-checked', 'play', 'quiz', 9, '{"en": "Why is my prize being checked?", "fr": "Pourquoi mon prix est-il vérifié ?"}', '{"en": "Sometimes a game needs a closer look before the prize is paid, to keep it fair for everyone. It is paid by itself after 72 hours unless something is wrong. You can write to us at any time.", "fr": "Parfois une partie demande un regard de plus avant de payer le prix, pour rester juste avec tous. Il est payé tout seul après 72 heures, sauf problème. Vous pouvez nous écrire à tout moment."}'),
('answer-wrong', 'play', '', 10, '{"en": "I think an answer is wrong", "fr": "Je pense qu’une réponse est fausse"}', '{"en": "After the game, open the question and tap Report this answer. If you are right, the question is corrected and you get 100 play credit.", "fr": "Après la partie, ouvrez la question et touchez Signaler cette réponse. Si vous avez raison, la question est corrigée et vous recevez 100 de crédit de jeu."}'),
('forgot-pin', 'account', 'security', 11, '{"en": "I forgot my PIN", "fr": "J’ai oublié mon code PIN"}', '{"en": "1. Open Profile, then Security.\n2. Tap Change your PIN, then Forgot your PIN?\n3. Type the code we send you and choose a new PIN.\nYou can play straight away. Withdrawals open again after 24 hours.", "fr": "1. Ouvrez Profil, puis Sécurité.\n2. Touchez Changer votre code PIN, puis Code PIN oublié ?\n3. Tapez le code que nous vous envoyons et choisissez un nouveau code PIN.\nVous pouvez jouer tout de suite. Les retraits rouvrent après 24 heures."}'),
('forgot-password', 'account', '', 12, '{"en": "I forgot my password", "fr": "J’ai oublié mon mot de passe"}', '{"en": "On the sign-in page tap Forgot password and enter your email. We send you a code to choose a new one. Look in your spam folder too.", "fr": "Sur la page de connexion, touchez Mot de passe oublié et entrez votre e-mail. Nous vous envoyons un code pour en choisir un nouveau. Regardez aussi dans les spams."}'),
('someone-in', 'account', 'devices', 13, '{"en": "Someone else is using my account", "fr": "Quelqu’un utilise mon compte"}', '{"en": "1. Open Profile, then Devices, and sign out the ones you do not know.\n2. Change your password and your PIN in Security.\n3. Write to us so we can check your account.\nAcademix never asks for your PIN or password.", "fr": "1. Ouvrez Profil, puis Appareils, et déconnectez ceux que vous ne connaissez pas.\n2. Changez votre mot de passe et votre code PIN dans Sécurité.\n3. Écrivez-nous pour que nous vérifiions votre compte.\nAcademix ne demande jamais votre code PIN ni votre mot de passe."}'),
('under-18', 'account', '', 14, '{"en": "Can I play if I am under 18?", "fr": "Puis-je jouer si j’ai moins de 18 ans ?"}', '{"en": "Yes, the free quizzes, with a parent’s approval. Paid games and cash are for people of 18 and over.", "fr": "Oui, aux quiz gratuits, avec l’accord d’un parent. Les parties payantes et l’argent sont réservés aux 18 ans et plus."}'),
('invite', 'share', 'friends', 15, '{"en": "What do I get for inviting a friend?", "fr": "Que gagne-t-on à inviter un ami ?"}', '{"en": "You each get 50 play credit when your friend plays their first paid game. You earn more when they add money and keep playing. Your link is in Reward, under Friends.", "fr": "Vous recevez chacun 50 de crédit de jeu quand votre ami joue sa première partie payante. Vous gagnez plus quand il ajoute de l’argent et continue à jouer. Votre lien est dans Récompense, sous Amis."}'),
('countries', 'share', '', 16, '{"en": "Where can I play?", "fr": "Où puis-je jouer ?"}', '{"en": "Paid games are open in Nigeria. In Rwanda you can play everything that is free; paid games and adding money are not open there yet.", "fr": "Les parties payantes sont ouvertes au Nigeria. Au Rwanda, vous pouvez jouer à tout ce qui est gratuit ; les parties payantes et l’ajout d’argent n’y sont pas encore ouverts."}')
ON CONFLICT (slug) DO UPDATE SET topic = excluded.topic, goes = excluded.goes, rank = excluded.rank, title = excluded.title, body = excluded.body, updated_at = now();

DO $$ DECLARE f record; BEGIN
  FOR f IN SELECT p.oid::regprocedure AS sig, p.proname AS n FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('_is_help_agent', '_help_name', '_help_nudge', '_help_call', '_tell_line', '_tell_last', '_tell_new', '_tell_wrong', 'help_picture_room', 'help_picture_ok', 'tell_us', 'tell_us_more', 'tell_us_sorted', 'tell_us_mine', 'tell_thread', 'tell_desk', 'tell_take', 'tell_answer', 'help_person', 'help_public', 'help_me', 'help_duty', 'help_agents', 'help_agent_save', 'help_status_save') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', f.sig);
    IF f.n NOT LIKE '\_%' THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f.sig); END IF;
    IF f.n IN ('tell_us', 'help_public') THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', f.sig); END IF;
  END LOOP; END $$;
SELECT cron.schedule('tell-us-tidy', '35 3 * * *', $c$UPDATE public.tell_us_table SET mark = NULL WHERE mark IS NOT NULL AND created_at < now() - interval '7 days';
  UPDATE public.tell_us_table SET state = 'done' WHERE state = 'asked' AND last_at < now() - interval '7 days'$c$);
COMMIT;
NOTIFY pgrst, 'reload schema';
