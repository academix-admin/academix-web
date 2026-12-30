-- _reels_01_library: our reels in one place, and posting them (owner, 30 Dec 2026: "can you be posting to ig and others for me and also have a place
-- we can be saving them so we also have a place we could download them easily over the internet").
-- THE PLACE: the `reels` bucket holds each video and cover, reel_table says what it is. Management's Reels tab plays, downloads and shares them.
-- POSTING: an administrator says yes to each reel by putting it in the line (or "post now"). With `daily` on, one a day goes to Instagram by itself; nothing that
-- nobody said yes to ever goes out. The other apps (TikTok, YouTube) only let a reviewed company app post for you, so there it is one tap from the phone, and ticked off here.
-- A QUESTION ON A QUIET DAY (owner, 30 Dec: "more autonomous means that can help marketing"): with `questions` on, a day with no reel in the line posts a picture of one
-- question from our own checked quizzes instead, never the same one twice. Its answer is never in the post.
-- THE WORKER is management's own server route (/api/reels). It may do only what the three reel_job_* functions do, and proves itself with `reel_worker_key` from the vault.
BEGIN;
CREATE TABLE public.reel_table (
  reel text PRIMARY KEY CHECK (reel ~ '^[a-z0-9][a-z0-9-]{1,39}$'),
  title text NOT NULL CHECK (char_length(title) BETWEEN 2 AND 80),
  kind text NOT NULL CHECK (kind IN ('story', 'meme', 'explainer', 'challenge', 'choice', 'chat', 'riddle', 'other')),
  caption text NOT NULL DEFAULT '' CHECK (char_length(caption) <= 2200),
  goes text CHECK (goes ~ '^/[a-z0-9/-]{0,60}$'),
  video text NOT NULL, cover text, seconds numeric(6, 1) CHECK (seconds BETWEEN 1 AND 900), bytes bigint,
  made_by uuid, made_at timestamptz NOT NULL DEFAULT now(), gone_at timestamptz
);
CREATE TABLE public.reel_post_table (
  post_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reel text REFERENCES public.reel_table (reel) ON DELETE CASCADE,
  question uuid,   -- the shared quiz's question, for a picture; kept by its id so it is never asked twice
  CHECK ((reel IS NULL) <> (question IS NULL)),
  place text NOT NULL CHECK (place IN ('instagram', 'tiktok', 'youtube', 'facebook', 'whatsapp', 'x')),
  state text NOT NULL CHECK (state IN ('line', 'now', 'sending', 'posted', 'failed')),
  by_hand boolean NOT NULL DEFAULT false,
  container text, tries int NOT NULL DEFAULT 0, url text, why text,
  asked_by uuid, asked_at timestamptz NOT NULL DEFAULT now(), sent_at timestamptz, done_at timestamptz
);
CREATE UNIQUE INDEX reel_post_table_once ON public.reel_post_table (reel, place) WHERE state <> 'failed';   -- a reel goes to a place once
CREATE UNIQUE INDEX reel_post_table_question ON public.reel_post_table (question, place);
CREATE INDEX reel_post_table_line ON public.reel_post_table (asked_at) WHERE state IN ('line', 'now', 'sending');
CREATE TABLE public.reel_setting_table (
  one boolean PRIMARY KEY DEFAULT true CHECK (one), daily boolean NOT NULL DEFAULT false, questions boolean NOT NULL DEFAULT false,
  instagram_id text, instagram_name text, key_until timestamptz, note text, changed_by uuid, changed_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.reel_setting_table DEFAULT VALUES;
ALTER TABLE public.reel_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.reel_post_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.reel_setting_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.reel_table, public.reel_post_table, public.reel_setting_table FROM PUBLIC, anon, authenticated;

-- Adverts are for everybody, and Instagram fetches the file from its address, so the bucket is public to read. Only an administrator adds to it, and nobody can list it.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types) VALUES ('reels', 'reels', true, 52428800, ARRAY['video/mp4', 'image/jpeg'])
  ON CONFLICT (id) DO UPDATE SET public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
CREATE FUNCTION public.reel_may_add() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$ SELECT coalesce(_is_examiner(auth.uid()), false) $f$;
REVOKE ALL ON FUNCTION public.reel_may_add() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reel_may_add() TO authenticated;
DROP POLICY IF EXISTS reels_add ON storage.objects;
CREATE POLICY reels_add ON storage.objects FOR INSERT TO authenticated WITH CHECK (bucket_id = 'reels' AND (SELECT public.reel_may_add()));

-- STAFF. Everybody with the numbers job sees them; an administrator adds, says yes and connects.
CREATE FUNCTION public.reel_desk() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _may('numbers') THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  RETURN (SELECT jsonb_build_object('status', 'Reel.ok', 'daily', s.daily, 'questions', s.questions, 'instagram', s.instagram_name, 'until', s.key_until, 'note', s.note,
    'reels', coalesce((SELECT jsonb_agg(jsonb_build_object('reel', r.reel, 'title', r.title, 'kind', r.kind, 'caption', r.caption, 'goes', r.goes, 'video', r.video, 'cover', r.cover, 'seconds', r.seconds, 'bytes', r.bytes, 'at', r.made_at,
        'posts', coalesce((SELECT jsonb_object_agg(p.place, jsonb_build_object('state', p.state, 'url', p.url, 'why', p.why, 'by_hand', p.by_hand, 'at', coalesce(p.done_at, p.asked_at)))
                             FROM (SELECT DISTINCT ON (place) * FROM reel_post_table x WHERE x.reel = r.reel ORDER BY place, asked_at DESC) p), '{}')) ORDER BY r.made_at DESC, r.reel)
      FROM (SELECT * FROM reel_table WHERE gone_at IS NULL ORDER BY made_at DESC, reel LIMIT 200) r), '[]'),
    'pictures', coalesce((SELECT jsonb_agg(jsonb_build_object('body', x.share_question_body, 'state', x.state, 'url', x.url, 'why', x.why, 'at', coalesce(x.done_at, x.asked_at)) ORDER BY x.asked_at DESC)
      FROM (SELECT p.*, q.share_question_body FROM reel_post_table p JOIN share_question_table q ON q.share_question_id = p.question ORDER BY p.asked_at DESC LIMIT 5) x), '[]'),
    'line', (SELECT coalesce(jsonb_agg(reel ORDER BY asked_at), '[]') FROM reel_post_table WHERE state = 'line')) FROM reel_setting_table s);
END $f$;
CREATE FUNCTION public._reel_put(p jsonb, p_by uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  INSERT INTO reel_table (reel, title, kind, caption, goes, video, cover, seconds, bytes, made_by)
  VALUES (lower(btrim(p ->> 'reel')), btrim(p ->> 'title'), p ->> 'kind', btrim(coalesce(p ->> 'caption', '')), nullif(p ->> 'goes', ''), p ->> 'video', p ->> 'cover', (p ->> 'seconds')::numeric, (p ->> 'bytes')::bigint, p_by)
  ON CONFLICT (reel) DO UPDATE SET title = excluded.title, kind = excluded.kind, caption = excluded.caption, goes = excluded.goes, video = excluded.video, cover = excluded.cover, seconds = excluded.seconds, bytes = excluded.bytes, gone_at = NULL;
  RETURN '{"status": "Reel.ok"}';
EXCEPTION WHEN check_violation OR not_null_violation OR invalid_text_representation OR numeric_value_out_of_range THEN RETURN '{"status": "Reel.bad"}';
END $f$;
CREATE FUNCTION public.reel_save(p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  RETURN _reel_put(p, auth.uid());
END $f$;
CREATE FUNCTION public.reel_remove(p_reel text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF EXISTS (SELECT 1 FROM reel_post_table WHERE reel = p_reel AND state = 'sending') THEN RETURN '{"status": "Reel.busy"}'; END IF;
  DELETE FROM reel_post_table WHERE reel = p_reel AND state IN ('line', 'now');
  UPDATE reel_table SET gone_at = now() WHERE reel = p_reel AND gone_at IS NULL;
  RETURN '{"status": "Reel.ok"}';
END $f$;
-- p_do: `line` (its turn comes), `now`, `out` (not after all), `hand` (posted from the phone), `unhand`.
CREATE FUNCTION public.reel_post(p_reel text, p_place text, p_do text, p_url text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF NOT EXISTS (SELECT 1 FROM reel_table WHERE reel = p_reel AND gone_at IS NULL) THEN RETURN '{"status": "Reel.gone"}'; END IF;
  IF p_do IN ('line', 'now') THEN
    IF p_place <> 'instagram' THEN RETURN '{"status": "Reel.by_hand_only"}'; END IF;
    IF (SELECT instagram_id IS NULL FROM reel_setting_table) THEN RETURN '{"status": "Reel.not_connected"}'; END IF;
    UPDATE reel_post_table SET state = p_do, asked_by = auth.uid(), asked_at = now() WHERE reel = p_reel AND place = p_place AND state IN ('line', 'now');
    IF NOT FOUND THEN
      INSERT INTO reel_post_table (reel, place, state, asked_by) VALUES (p_reel, p_place, p_do, auth.uid()) ON CONFLICT DO NOTHING;
      IF NOT FOUND THEN RETURN '{"status": "Reel.already"}'; END IF;
    END IF;
  ELSIF p_do = 'out' THEN DELETE FROM reel_post_table WHERE reel = p_reel AND place = p_place AND state IN ('line', 'now');
  ELSIF p_do = 'hand' THEN
    DELETE FROM reel_post_table WHERE reel = p_reel AND place = p_place AND state IN ('line', 'now');
    INSERT INTO reel_post_table (reel, place, state, by_hand, url, asked_by, done_at) VALUES (p_reel, p_place, 'posted', true, CASE WHEN p_url ~ '^https://' THEN left(p_url, 300) END, auth.uid(), now()) ON CONFLICT DO NOTHING;
    IF NOT FOUND THEN RETURN '{"status": "Reel.already"}'; END IF;
  ELSIF p_do = 'unhand' THEN DELETE FROM reel_post_table WHERE reel = p_reel AND place = p_place AND state = 'posted' AND by_hand;
  ELSE RETURN '{"status": "Reel.bad"}'; END IF;
  RETURN '{"status": "Reel.ok"}';
EXCEPTION WHEN check_violation THEN RETURN '{"status": "Reel.bad"}';
END $f$;
-- p_questions null: as it is.
CREATE FUNCTION public.reel_daily(p_on boolean, p_questions boolean DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF (p_on OR p_questions) AND (SELECT instagram_id IS NULL FROM reel_setting_table) THEN RETURN '{"status": "Reel.not_connected"}'; END IF;
  UPDATE reel_setting_table SET daily = coalesce(p_on, daily), questions = coalesce(p_questions, questions), note = NULL, changed_by = auth.uid(), changed_at = now();
  RETURN '{"status": "Reel.ok"}';
END $f$;

-- Instagram's key is kept in the vault, never in a table and never sent back to a browser.
CREATE FUNCTION public._reel_key(p_name text, p_value text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v uuid := (SELECT id FROM vault.secrets WHERE name = p_name LIMIT 1);
BEGIN
  IF v IS NULL THEN PERFORM vault.create_secret(p_value, p_name, 'Set by _reels_01'); ELSE PERFORM vault.update_secret(v, p_value); END IF;
END $f$;
-- The account is what Instagram itself said about this key (the server route asks first). p_id null: disconnect.
CREATE FUNCTION public.reel_connect(p_id text, p_name text, p_key text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF p_id IS NULL THEN
    PERFORM _reel_key('instagram_key', 'none');
    UPDATE reel_setting_table SET instagram_id = NULL, instagram_name = NULL, key_until = NULL, daily = false, questions = false, note = NULL, changed_by = auth.uid(), changed_at = now();
    DELETE FROM reel_post_table WHERE state IN ('line', 'now');
    RETURN '{"status": "Reel.ok"}';
  END IF;
  IF p_id !~ '^[0-9]{5,30}$' OR char_length(coalesce(p_key, '')) NOT BETWEEN 40 AND 1000 OR coalesce(p_name, '') !~ '^[A-Za-z0-9._]{1,40}$' THEN RETURN '{"status": "Reel.bad"}'; END IF;
  PERFORM _reel_key('instagram_key', p_key);
  UPDATE reel_setting_table SET instagram_id = p_id, instagram_name = p_name, key_until = now() + interval '60 days', note = NULL, changed_by = auth.uid(), changed_at = now();
  RETURN '{"status": "Reel.ok"}';
END $f$;

-- THE WORKER.
CREATE FUNCTION public._reel_worker(p_key text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT char_length(coalesce(p_key, '')) >= 32 AND EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name = 'reel_worker_key' AND decrypted_secret = p_key) $f$;
-- What to post. `p_daily`: the once-a-day visit, which may take the next in line when nothing went out since yesterday. One left half way (the server stopped) is picked up again with its container.
CREATE FUNCTION public.reel_job_take(p_key text, p_daily boolean DEFAULT false) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE j reel_post_table; r reel_table; s reel_setting_table; v_id uuid; v_quiet boolean; v_picture jsonb;
BEGIN
  IF NOT _reel_worker(p_key) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  SELECT * INTO s FROM reel_setting_table FOR UPDATE;   -- one at a time
  IF s.instagram_id IS NULL THEN RETURN '{"status": "Reel.nothing"}'; END IF;
  UPDATE reel_post_table SET state = 'failed', why = 'gave_up', done_at = now() WHERE state = 'sending' AND tries >= 5 AND sent_at < now() - interval '3 minutes';
  SELECT post_id INTO v_id FROM reel_post_table WHERE state = 'sending' AND sent_at < now() - interval '3 minutes' ORDER BY sent_at LIMIT 1;
  IF v_id IS NULL THEN SELECT post_id INTO v_id FROM reel_post_table WHERE state = 'now' ORDER BY asked_at LIMIT 1; END IF;
  v_quiet := v_id IS NULL AND p_daily AND NOT EXISTS (SELECT 1 FROM reel_post_table WHERE place = 'instagram' AND NOT by_hand AND state IN ('posted', 'sending') AND sent_at > now() - interval '20 hours');
  IF v_quiet AND s.daily THEN SELECT post_id INTO v_id FROM reel_post_table WHERE state = 'line' ORDER BY asked_at LIMIT 1; END IF;
  IF v_quiet AND v_id IS NULL AND s.questions THEN
    -- Short enough to read on a picture, from a quiz of ours that has been checked, and another topic than last time.
    INSERT INTO reel_post_table (question, place, state)
    SELECT q.share_question_id, 'instagram', 'now' FROM feed_quiz_table f JOIN share_quiz_table z USING (share_quiz_id) JOIN share_question_table q USING (share_quiz_id)
     WHERE f.maker = (SELECT official FROM feed_setting_table) AND f.checked_at IS NOT NULL AND f.hidden_at IS NULL AND f.locale = 'en' AND char_length(q.share_question_body) <= 90
       AND (SELECT count(*) BETWEEN 3 AND 4 AND max(char_length(o.share_option_body)) <= 34 FROM share_option_table o WHERE o.share_question_id = q.share_question_id)
       AND NOT EXISTS (SELECT 1 FROM reel_post_table p WHERE p.question = q.share_question_id)
     ORDER BY (f.feed_topic = (SELECT g.feed_topic FROM reel_post_table p JOIN share_question_table u ON u.share_question_id = p.question JOIN feed_quiz_table g ON g.share_quiz_id = u.share_quiz_id ORDER BY p.asked_at DESC LIMIT 1)) IS TRUE, random() LIMIT 1
    RETURNING post_id INTO v_id;
  END IF;
  IF v_id IS NULL THEN RETURN jsonb_build_object('status', 'Reel.nothing', 'renew', s.key_until < now() + interval '30 days', 'instagram_key', CASE WHEN s.key_until < now() + interval '30 days' THEN (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'instagram_key') END); END IF;
  UPDATE reel_post_table SET state = 'sending', tries = tries + 1, sent_at = now(), why = NULL WHERE post_id = v_id RETURNING * INTO j;
  SELECT * INTO r FROM reel_table WHERE reel = j.reel;
  IF j.question IS NOT NULL THEN
    SELECT jsonb_build_object('question', q.share_question_id, 'code', z.share_quiz_code, 'topic', f.feed_topic, 'body', q.share_question_body, 'options', (SELECT jsonb_agg(o.share_option_body ORDER BY o.share_option_position) FROM share_option_table o WHERE o.share_question_id = q.share_question_id))
      INTO v_picture FROM share_question_table q JOIN share_quiz_table z USING (share_quiz_id) JOIN feed_quiz_table f USING (share_quiz_id) WHERE q.share_question_id = j.question;
  END IF;
  RETURN jsonb_build_object('status', 'Reel.ok', 'post', j.post_id, 'picture', v_picture, 'container', j.container, 'video', r.video, 'cover', r.cover, 'caption', r.caption, 'instagram_id', s.instagram_id, 'renew', s.key_until < now() + interval '30 days',
    'instagram_key', (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'instagram_key'));
END $f$;
CREATE FUNCTION public.reel_job_say(p_key text, p_post uuid, p_container text DEFAULT NULL, p_url text DEFAULT NULL, p_done boolean DEFAULT false, p_why text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _reel_worker(p_key) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  UPDATE reel_post_table SET container = coalesce(left(p_container, 60), container), url = coalesce(CASE WHEN p_url ~ '^https://' THEN left(p_url, 300) END, url),
    state = CASE WHEN p_done THEN 'posted' WHEN p_why IS NOT NULL THEN 'failed' ELSE state END, why = left(p_why, 200), done_at = CASE WHEN p_done OR p_why IS NOT NULL THEN now() END WHERE post_id = p_post AND state = 'sending';
  IF NOT FOUND THEN RETURN '{"status": "Reel.gone"}'; END IF;
  IF p_why IS NOT NULL THEN UPDATE reel_setting_table SET note = 'last_failed', daily = daily AND p_why <> 'key', questions = questions AND p_why <> 'key'; ELSIF p_done THEN UPDATE reel_setting_table SET note = NULL; END IF;
  RETURN '{"status": "Reel.ok"}';
END $f$;
-- Instagram's key lives 60 days and is renewed long before.
CREATE FUNCTION public.reel_job_key(p_key text, p_new text, p_seconds int) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _reel_worker(p_key) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF char_length(coalesce(p_new, '')) NOT BETWEEN 40 AND 1000 OR p_seconds NOT BETWEEN 86400 AND 31536000 THEN RETURN '{"status": "Reel.bad"}'; END IF;
  PERFORM _reel_key('instagram_key', p_new);
  UPDATE reel_setting_table SET key_until = now() + make_interval(secs => p_seconds) WHERE instagram_id IS NOT NULL;
  RETURN '{"status": "Reel.ok"}';
END $f$;

REVOKE ALL ON FUNCTION public._reel_put(jsonb, uuid), public._reel_key(text, text), public._reel_worker(text), public.reel_desk(), public.reel_save(jsonb), public.reel_remove(text), public.reel_post(text, text, text, text), public.reel_daily(boolean, boolean),
  public.reel_connect(text, text, text), public.reel_job_take(text, boolean), public.reel_job_say(text, uuid, text, text, boolean, text), public.reel_job_key(text, text, int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reel_desk(), public.reel_save(jsonb), public.reel_remove(text), public.reel_post(text, text, text, text), public.reel_daily(boolean, boolean), public.reel_connect(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reel_job_take(text, boolean), public.reel_job_say(text, uuid, text, text, boolean, text), public.reel_job_key(text, text, int) TO anon;
GRANT EXECUTE ON FUNCTION public._reel_put(jsonb, uuid) TO service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
