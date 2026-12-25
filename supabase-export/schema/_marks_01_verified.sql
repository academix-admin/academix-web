-- _marks_01_verified: the two marks (ACADEMIX_PLAN Part XI, item 6).
-- The round seal: this is really that person (blue) or business (gold). Proof: a code of theirs on a public page they control, and for a
-- business its CAC number; an examiner looks. No identity papers are asked for or kept. A new name or username ends the seal, so a
-- verified account can't turn into someone else. A seal is never sold and never counts in the feed's ranking.
-- The shield: any maker may ask Academix to check a quiz of theirs.
BEGIN;
CREATE TABLE public.verified_table (
  users_id uuid PRIMARY KEY REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('person', 'business')),
  link text NOT NULL,
  number text,
  verified_at timestamptz NOT NULL DEFAULT now(),
  verified_by uuid,
  ended_at timestamptz,
  ended_why text CHECK (ended_why IN ('name', 'examiner'))
);
CREATE TABLE public.verify_request_table (   -- every asking, kept
  verify_request_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('person', 'business')),
  link text NOT NULL,
  number text,
  status text NOT NULL DEFAULT 'waiting' CHECK (status IN ('waiting', 'approved', 'declined', 'withdrawn')),
  reason text CHECK (reason IN ('link', 'name', 'number', 'other')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  decided_at timestamptz,
  decided_by uuid
);
CREATE UNIQUE INDEX verify_request_one_waiting ON public.verify_request_table (users_id) WHERE status = 'waiting';
CREATE INDEX verify_request_queue ON public.verify_request_table (created_at) WHERE status = 'waiting';
CREATE INDEX verify_request_person ON public.verify_request_table (users_id, created_at DESC);
ALTER TABLE public.verified_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.verify_request_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.verified_table, public.verify_request_table FROM PUBLIC, anon, authenticated;
ALTER TABLE public.feed_quiz_table ADD COLUMN ask_at timestamptz, ADD COLUMN ask_no_at timestamptz;   -- the maker asked for the shield; and was told no
CREATE INDEX feed_quiz_asked_idx ON public.feed_quiz_table (ask_at) WHERE ask_at IS NOT NULL AND ask_no_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL;

-- Five new things to tell people. (_notify never stops its caller, so a kind missing here would be lost without a word.)
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked'));

-- 'person', 'business' or nothing. Academix's own account is a business.
CREATE FUNCTION public._seal(p_uid uuid) RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $f$
  SELECT CASE WHEN EXISTS (SELECT 1 FROM public.feed_setting_table WHERE official = p_uid) THEN 'business'
    ELSE (SELECT kind FROM public.verified_table WHERE users_id = p_uid AND ended_at IS NULL) END $f$;
-- What a person puts on their page. The same each time they look; it proves the page is theirs, so it needn't be secret.
CREATE FUNCTION public._verify_code(p_uid uuid) RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $f$ SELECT 'academix-' || left(md5('seal:' || p_uid::text), 8) $f$;

CREATE FUNCTION public.verify_status() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account(); r verify_request_table; v verified_table;
BEGIN
  SELECT * INTO v FROM verified_table WHERE users_id = v_uid;
  SELECT * INTO r FROM verify_request_table WHERE users_id = v_uid ORDER BY created_at DESC LIMIT 1;
  RETURN jsonb_build_object('status', 'Verify.ok', 'seal', _seal(v_uid), 'ended', CASE WHEN v.ended_at IS NOT NULL THEN v.ended_why END, 'adult', _share_is_adult(v_uid),
    'code', _verify_code(v_uid), 'name', (SELECT users_names FROM users_table WHERE users_id = v_uid),
    'request', CASE WHEN r.status IN ('waiting', 'declined') THEN jsonb_build_object('id', r.verify_request_id, 'kind', r.kind, 'link', r.link, 'number', r.number, 'status', r.status, 'reason', r.reason) END);
END $f$;

CREATE FUNCTION public.verify_send(p_kind text, p_link text, p_number text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account(); v_link text := btrim(coalesce(p_link, '')); v_number text := upper(regexp_replace(coalesce(p_number, ''), '[^A-Za-z0-9]', '', 'g'));
BEGIN
  IF NOT coalesce(_share_is_adult(v_uid), false) THEN RETURN '{"status": "Verify.adults_only"}'; END IF;
  IF p_kind IS NULL OR p_kind NOT IN ('person', 'business') THEN RETURN '{"status": "Verify.bad_kind"}'; END IF;
  IF v_link !~* '^https?://' THEN v_link := 'https://' || v_link; END IF;
  -- An ordinary web address: no sign-in part, port or odd characters, so what an examiner opens is what they see.
  IF char_length(v_link) > 200 OR v_link !~* '^https?://([a-z0-9-]+\.)+[a-z]{2,}(/[A-Za-z0-9._~/?=&%@+-]*)?$' THEN RETURN '{"status": "Verify.bad_link"}'; END IF;
  IF p_kind = 'business' AND v_number !~ '^(RC|BN|IT|LP|LLP)?[0-9]{3,9}$' THEN RETURN '{"status": "Verify.bad_number"}'; END IF;
  IF _seal(v_uid) IS NOT NULL THEN RETURN '{"status": "Verify.already"}'; END IF;
  IF (SELECT count(*) FROM verify_request_table WHERE users_id = v_uid AND created_at > now() - interval '30 days') >= 5 THEN RETURN '{"status": "Verify.too_many"}'; END IF;
  INSERT INTO verify_request_table (users_id, kind, link, number) VALUES (v_uid, p_kind, v_link, CASE WHEN p_kind = 'business' THEN v_number END) ON CONFLICT DO NOTHING;
  RETURN CASE WHEN FOUND THEN '{"status": "Verify.ok"}' ELSE '{"status": "Verify.waiting"}' END::jsonb;
END $f$;

CREATE FUNCTION public.verify_withdraw() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  UPDATE verify_request_table SET status = 'withdrawn', decided_at = now() WHERE users_id = _share_account() AND status = 'waiting';
  RETURN '{"status": "Verify.ok"}';
END $f$;

-- ---------------------------------------------------------------- examiners
CREATE FUNCTION public.verify_queue(p_limit int DEFAULT 20) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Verify.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Verify.ok', 'waiting', (SELECT count(*) FROM verify_request_table WHERE status = 'waiting'),
    'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', r.verify_request_id, 'kind', r.kind, 'link', r.link, 'number', r.number, 'at', r.created_at, 'code', _verify_code(r.users_id),
        'user', r.users_id, 'name', u.users_names, 'username', u.users_username, 'image', u.users_image, 'mine', r.users_id = auth.uid(),
        'followers', (SELECT count(*) FROM users_followers_table f WHERE f.users_creator_id = r.users_id), 'quizzes', (SELECT count(*) FROM feed_quiz_table f WHERE f.maker = r.users_id AND f.hidden_at IS NULL),
        'declined', (SELECT count(*) FROM verify_request_table o WHERE o.users_id = r.users_id AND o.status = 'declined')) ORDER BY r.created_at)
      FROM (SELECT * FROM verify_request_table WHERE status = 'waiting' ORDER BY created_at LIMIT greatest(1, least(coalesce(p_limit, 20), 50))) r JOIN users_table u USING (users_id)), '[]'));
END $f$;

CREATE FUNCTION public.verify_decide(p_request uuid, p_ok boolean, p_reason text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := auth.uid(); r verify_request_table;
BEGIN
  IF NOT _is_examiner(v_uid) THEN RETURN '{"status": "Verify.not_allowed"}'; END IF;
  IF p_ok IS NULL OR (NOT p_ok AND (p_reason IS NULL OR p_reason NOT IN ('link', 'name', 'number', 'other'))) THEN RETURN '{"status": "Verify.reason_needed"}'; END IF;
  UPDATE verify_request_table SET status = CASE WHEN p_ok THEN 'approved' ELSE 'declined' END, reason = CASE WHEN NOT p_ok THEN p_reason END, decided_at = now(), decided_by = v_uid
   WHERE verify_request_id = p_request AND status = 'waiting' AND users_id <> v_uid RETURNING * INTO r;   -- never your own
  IF NOT FOUND THEN RETURN '{"status": "Verify.gone"}'; END IF;
  IF p_ok THEN
    INSERT INTO verified_table (users_id, kind, link, number, verified_by) VALUES (r.users_id, r.kind, r.link, r.number, v_uid)
    ON CONFLICT (users_id) DO UPDATE SET kind = excluded.kind, link = excluded.link, number = excluded.number, verified_at = now(), verified_by = v_uid, ended_at = NULL, ended_why = NULL;
  END IF;
  PERFORM _notify(r.users_id, CASE WHEN p_ok THEN 'verified' ELSE 'verify_no' END, 'verify:' || r.verify_request_id, jsonb_build_object('seal', r.kind, 'reason', r.reason));
  RETURN '{"status": "Verify.ok"}';
END $f$;

CREATE FUNCTION public._seal_end(p_uid uuid, p_why text) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  UPDATE verified_table SET ended_at = now(), ended_why = p_why WHERE users_id = p_uid AND ended_at IS NULL;
  IF NOT FOUND THEN RETURN false; END IF;
  PERFORM _notify(p_uid, 'seal_off', 'seal_off:' || extract(epoch FROM clock_timestamp())::bigint, jsonb_build_object('why', p_why));
  RETURN true;
END $f$;
CREATE FUNCTION public.verify_remove(p_user uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Verify.not_allowed"}'; END IF;
  RETURN CASE WHEN _seal_end(p_user, 'examiner') THEN '{"status": "Verify.ok"}' ELSE '{"status": "Verify.gone"}' END::jsonb;
END $f$;

-- Someone else's name after the check is exactly what a seal must not allow. A change of capitals or spacing is not a new name.
-- A request still waiting was made under the old name, so it goes back too.
CREATE FUNCTION public._seal_on_rename() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  PERFORM _seal_end(NEW.users_id, 'name');
  UPDATE verify_request_table SET status = 'withdrawn', decided_at = now() WHERE users_id = NEW.users_id AND status = 'waiting';
  RETURN NULL;
END $f$;
CREATE TRIGGER seal_on_rename AFTER UPDATE OF users_names, users_username ON public.users_table FOR EACH ROW
  WHEN (lower(regexp_replace(OLD.users_names, '\s+', ' ', 'g')) IS DISTINCT FROM lower(regexp_replace(NEW.users_names, '\s+', ' ', 'g')) OR lower(OLD.users_username) IS DISTINCT FROM lower(NEW.users_username))
  EXECUTE FUNCTION public._seal_on_rename();

-- ---------------------------------------------------------------- the shield, asked for
CREATE FUNCTION public.feed_ask_check(p_quiz uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := _share_account();
BEGIN
  IF (SELECT count(*) FROM feed_quiz_table WHERE maker = v_uid AND ask_at > now() - interval '1 day') >= 5 THEN RETURN '{"status": "Feed.ask_later"}'; END IF;
  UPDATE feed_quiz_table SET ask_at = now() WHERE share_quiz_id = p_quiz AND maker = v_uid AND ask_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL;
  RETURN CASE WHEN FOUND OR EXISTS (SELECT 1 FROM feed_quiz_table WHERE share_quiz_id = p_quiz AND maker = v_uid AND ask_at IS NOT NULL) THEN '{"status": "Feed.ok"}' ELSE '{"status": "Feed.gone"}' END::jsonb;
END $f$;
CREATE FUNCTION public.feed_ask_queue(p_limit int DEFAULT 10) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Feed.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', f.share_quiz_id, 'title', s.share_quiz_title, 'topic', f.feed_topic, 'scene', f.scene, 'username', u.users_username, 'seal', _seal(f.maker),
      'questions', (SELECT jsonb_agg(jsonb_build_object('body', q.share_question_body, 'note', q.share_question_note, 'options',
          (SELECT jsonb_agg(jsonb_build_object('text', o.share_option_body, 'correct', o.share_option_is_correct) ORDER BY o.share_option_position) FROM share_option_table o WHERE o.share_question_id = q.share_question_id)) ORDER BY q.share_question_position)
        FROM share_question_table q WHERE q.share_quiz_id = f.share_quiz_id)) ORDER BY f.ask_at)
    FROM (SELECT * FROM feed_quiz_table WHERE ask_at IS NOT NULL AND ask_no_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL AND maker <> auth.uid() ORDER BY ask_at LIMIT greatest(1, least(coalesce(p_limit, 10), 30))) f
    JOIN share_quiz_table s USING (share_quiz_id) JOIN users_table u ON u.users_id = f.maker), '[]'));
END $f$;
CREATE FUNCTION public.feed_ask_decide(p_quiz uuid, p_ok boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := auth.uid(); f feed_quiz_table;
BEGIN
  IF NOT _is_examiner(v_uid) THEN RETURN '{"status": "Feed.not_allowed"}'; END IF;
  UPDATE feed_quiz_table SET checked_at = CASE WHEN p_ok THEN now() END, checked_by = CASE WHEN p_ok THEN v_uid END, ask_no_at = CASE WHEN NOT p_ok THEN now() END
   WHERE share_quiz_id = p_quiz AND p_ok IS NOT NULL AND ask_at IS NOT NULL AND ask_no_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL AND maker <> v_uid RETURNING * INTO f;
  IF NOT FOUND THEN RETURN '{"status": "Feed.gone"}'; END IF;
  PERFORM _notify(f.maker, CASE WHEN p_ok THEN 'quiz_checked' ELSE 'quiz_not_checked' END, 'ask:' || p_quiz, jsonb_build_object('quiz', p_quiz, 'title', (SELECT share_quiz_title FROM share_quiz_table WHERE share_quiz_id = p_quiz)));
  RETURN '{"status": "Feed.ok"}';
END $f$;

-- ---------------------------------------------------------------- the marks where people see them: one line added to each of four live functions
DO $$
DECLARE e record; v_def text;
BEGIN
  FOR e IN SELECT * FROM (VALUES
    ('public._feed_quiz_json(uuid,uuid,text)', '''official'', f.maker =', '''seal'', _seal(f.maker), ''official'', f.maker ='),
    ('public._feed_quiz_json(uuid,uuid,text)', '''checked'', f.checked_at IS NOT NULL,', '''checked'', f.checked_at IS NOT NULL, ''asked'', CASE WHEN f.maker <> p_uid THEN NULL WHEN f.ask_no_at IS NOT NULL THEN ''no'' WHEN f.ask_at IS NOT NULL THEN ''waiting'' END,'),
    ('public.feed_search(text,text,integer)', '''quizzes'', x.n,', '''quizzes'', x.n, ''seal'', _seal(x.users_id),'),
    ('public.host_page(text,uuid)', '''you'', p_host_id = v_uid,', '''you'', p_host_id = v_uid, ''seal'', _seal(p_host_id),'),
    ('public.share_get_quiz(text)', '''image'', u.users_image)', '''image'', u.users_image, ''seal'', public._seal(u.users_id))')) v(f, was, now) LOOP
    v_def := replace(pg_get_functiondef(e.f::regprocedure), chr(13), '');
    IF (length(v_def) - length(replace(v_def, e.was, ''))) / length(e.was) <> 1 THEN RAISE EXCEPTION '% is not the version this migration knows; stop and look', e.f; END IF;
    EXECUTE replace(v_def, e.was, e.now);
  END LOOP;
END $$;

REVOKE ALL ON FUNCTION public._seal(uuid), public._verify_code(uuid), public.verify_status(), public.verify_send(text, text, text), public.verify_withdraw(), public.verify_queue(int), public.verify_decide(uuid, boolean, text),
  public._seal_end(uuid, text), public.verify_remove(uuid), public._seal_on_rename(), public.feed_ask_check(uuid), public.feed_ask_queue(int), public.feed_ask_decide(uuid, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verify_status(), public.verify_send(text, text, text), public.verify_withdraw(), public.verify_queue(int), public.verify_decide(uuid, boolean, text), public.verify_remove(uuid),
  public.feed_ask_check(uuid), public.feed_ask_queue(int), public.feed_ask_decide(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public._seal(uuid), public._verify_code(uuid), public._seal_end(uuid, text) TO service_role;
COMMIT;
