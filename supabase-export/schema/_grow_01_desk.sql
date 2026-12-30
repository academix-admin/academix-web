-- _grow_01_desk: the growth desk (owner, 30 Dec 2026: "academix management and academix do things autonomously with supervision ... bring in more people, usage, feedback").
-- Two halves. LINKS: every advert, reel, school or person gets its own link (…?via=name), and the desk shows who came, who played and who came back.
-- PLAYS: once a day the database finds the people a message would help, and proposes it. An administrator says yes or no, or lets that play run by itself.
-- Nothing here gives money or credit, reaches anyone outside Academix, or tells one person more than one thing in seven days.
BEGIN;
CREATE TABLE public.grow_link_table (
  slug text PRIMARY KEY CHECK (slug ~ '^[a-z0-9][a-z0-9-]{1,29}$'),
  name text NOT NULL CHECK (char_length(name) BETWEEN 2 AND 60),
  goes text NOT NULL CHECK (goes IN ('/', '/play', '/practise', '/try/quiz', '/tonight')),
  made_by uuid NOT NULL, made_at timestamptz NOT NULL DEFAULT now(), ended_at timestamptz
);
CREATE TABLE public.grow_open_table (slug text NOT NULL REFERENCES public.grow_link_table (slug) ON DELETE CASCADE, day date NOT NULL, opens int NOT NULL DEFAULT 0, PRIMARY KEY (slug, day));
-- The first link a new person came by. Never changed after.
CREATE TABLE public.grow_from_table (
  users_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  slug text NOT NULL REFERENCES public.grow_link_table (slug) ON DELETE CASCADE,
  guest boolean NOT NULL, came_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX grow_from_table_slug ON public.grow_from_table (slug);

CREATE TABLE public.grow_play_table (
  play text PRIMARY KEY CHECK (play IN ('share_again', 'make_one', 'how_is_it')),
  mode text NOT NULL DEFAULT 'ask' CHECK (mode IN ('off', 'ask', 'auto')),
  per_day int NOT NULL DEFAULT 200 CHECK (per_day BETWEEN 1 AND 5000),
  note text, changed_by uuid, changed_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.grow_play_table (play) VALUES ('share_again'), ('make_one'), ('how_is_it');
CREATE TABLE public.grow_run_table (
  run_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  play text NOT NULL REFERENCES public.grow_play_table (play),
  state text NOT NULL DEFAULT 'waiting' CHECK (state IN ('waiting', 'sent', 'no', 'late')),
  people int NOT NULL, held int NOT NULL,
  by_itself boolean NOT NULL DEFAULT false, decided_by uuid, decided_at timestamptz, made_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX grow_run_table_one ON public.grow_run_table (play) WHERE state = 'waiting';
CREATE INDEX grow_run_table_sent ON public.grow_run_table (play, decided_at) WHERE state = 'sent';
-- Who each message is for. told = false: one in ten is left out on purpose, so the desk can say whether the message made any difference.
CREATE TABLE public.grow_told_table (
  run_id uuid NOT NULL REFERENCES public.grow_run_table (run_id) ON DELETE CASCADE,
  users_id uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  told boolean NOT NULL, facts jsonb NOT NULL DEFAULT '{}', PRIMARY KEY (run_id, users_id)
);
CREATE INDEX grow_told_table_person ON public.grow_told_table (users_id);
ALTER TABLE public.grow_link_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.grow_open_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.grow_from_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.grow_play_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.grow_run_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.grow_told_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.grow_link_table, public.grow_open_table, public.grow_from_table, public.grow_play_table, public.grow_run_table, public.grow_told_table FROM PUBLIC, anon, authenticated;

ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
  ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight', 'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked',
   'pin_reset', 'team_answer', 'desk_waiting', 'games_open', 'password_changed', 'pin_changed', 'grow'));

-- Did this person play, answer or make anything between these two times?
CREATE FUNCTION public._grow_active(p_user uuid, p_from timestamptz, p_to timestamptz) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT EXISTS (SELECT 1 FROM feed_seen_table WHERE users_id = p_user AND answered_at >= p_from AND answered_at < p_to)
      OR EXISTS (SELECT 1 FROM share_attempt_table WHERE share_attempt_player = p_user AND share_attempt_started >= p_from AND share_attempt_started < p_to)
      OR EXISTS (SELECT 1 FROM practice_round_table WHERE users_id = p_user AND started_at >= p_from AND started_at < p_to)
      OR EXISTS (SELECT 1 FROM share_quiz_table WHERE share_quiz_owner = p_user AND share_quiz_created_at >= p_from AND share_quiz_created_at < p_to) $f$;

-- LINKS. Opening one counts once a browser (the page remembers); a made-up name counts nothing.
CREATE FUNCTION public.grow_open(p_slug text) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $f$
  INSERT INTO grow_open_table (slug, day, opens) SELECT slug, current_date, 1 FROM grow_link_table WHERE slug = lower(p_slug) AND ended_at IS NULL
  ON CONFLICT (slug, day) DO UPDATE SET opens = grow_open_table.opens + 1 $f$;
-- Someone new came by it. Only in their first day, and only the first link counts.
CREATE FUNCTION public.grow_came(p_slug text) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $f$
  INSERT INTO grow_from_table (users_id, slug, guest) SELECT u.id, l.slug, coalesce(u.is_anonymous, false) FROM auth.users u, grow_link_table l
   WHERE u.id = auth.uid() AND u.created_at > now() - interval '1 day' AND l.slug = lower(p_slug) AND l.ended_at IS NULL
  ON CONFLICT (users_id) DO NOTHING $f$;
CREATE FUNCTION public.grow_link_save(p_slug text, p_name text, p_goes text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_slug text := lower(btrim(coalesce(p_slug, ''))); v_name text := btrim(coalesce(p_name, ''));
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Grow.not_allowed"}'; END IF;
  IF v_slug !~ '^[a-z0-9][a-z0-9-]{1,29}$' THEN RETURN '{"status": "Grow.bad_slug"}'; END IF;
  IF char_length(v_name) NOT BETWEEN 2 AND 60 OR p_goes IS NULL OR p_goes NOT IN ('/', '/play', '/practise', '/try/quiz', '/tonight') THEN RETURN '{"status": "Grow.bad_link"}'; END IF;
  INSERT INTO grow_link_table (slug, name, goes, made_by) VALUES (v_slug, v_name, p_goes, auth.uid()) ON CONFLICT (slug) DO NOTHING;
  IF NOT FOUND THEN RETURN '{"status": "Grow.taken"}'; END IF;
  RETURN jsonb_build_object('status', 'Grow.ok', 'slug', v_slug);
END $f$;

-- PLAYS. Who each one is for today, and what the message is about. One thing a week for one person, whatever the play.
CREATE FUNCTION public._grow_who(p_play text, p_most int) RETURNS TABLE (users_id uuid, facts jsonb) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH who AS (
    -- Three or more people played your quiz this week: send it to more.
    SELECT DISTINCT ON (q.share_quiz_owner) q.share_quiz_owner AS u, jsonb_build_object('code', q.share_quiz_code, 'title', q.share_quiz_title, 'n', x.n) AS f
      FROM (SELECT share_quiz_id, count(DISTINCT share_attempt_player) AS n FROM share_attempt_table WHERE share_attempt_done > now() - interval '7 days' GROUP BY 1 HAVING count(DISTINCT share_attempt_player) >= 3) x
      JOIN share_quiz_table q USING (share_quiz_id) WHERE p_play = 'share_again' AND q.share_quiz_status = 'open' ORDER BY q.share_quiz_owner, x.n DESC
  ), more AS (
    SELECT u, f FROM who
    -- Played three quizzes this month and never made one.
    UNION ALL SELECT a.share_attempt_player, '{}'::jsonb FROM share_attempt_table a WHERE p_play = 'make_one' AND NOT a.share_attempt_guest AND a.share_attempt_done > now() - interval '30 days'
       AND NOT EXISTS (SELECT 1 FROM share_quiz_table q WHERE q.share_quiz_owner = a.share_attempt_player) GROUP BY 1 HAVING count(*) >= 3
    -- Three different days in two weeks, and never asked before: how is it?
    UNION ALL SELECT s.users_id, '{}'::jsonb FROM feed_seen_table s WHERE p_play = 'how_is_it' AND s.answered_at > now() - interval '14 days'
       AND NOT EXISTS (SELECT 1 FROM grow_told_table t JOIN grow_run_table r USING (run_id) WHERE t.users_id = s.users_id AND r.play = 'how_is_it' AND r.state = 'sent') GROUP BY 1 HAVING count(DISTINCT s.answered_at::date) >= 3
  )
  SELECT m.u, m.f FROM more m JOIN users_table p ON p.users_id = m.u
   WHERE NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = m.u AND a.is_anonymous) AND NOT _is_examiner(m.u)
     AND NOT EXISTS (SELECT 1 FROM grow_told_table t JOIN grow_run_table r USING (run_id) WHERE t.users_id = m.u AND (r.state = 'waiting' OR (r.state = 'sent' AND r.decided_at > now() - interval '7 days')))
   ORDER BY random() LIMIT p_most $f$;

-- What a play did in the last 30 days: of those told and those left out, how many were back within three days. Only messages old enough to know.
CREATE FUNCTION public._grow_result(p_play text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT jsonb_build_object('told', count(*) FILTER (WHERE told), 'told_back', count(*) FILTER (WHERE told AND back), 'held', count(*) FILTER (WHERE NOT told), 'held_back', count(*) FILTER (WHERE NOT told AND back))
    FROM (SELECT t.told, _grow_active(t.users_id, r.decided_at, r.decided_at + interval '3 days') AS back FROM grow_run_table r JOIN grow_told_table t USING (run_id)
           WHERE r.play = p_play AND r.state = 'sent' AND r.decided_at BETWEEN now() - interval '30 days' AND now() - interval '3 days') x $f$;

CREATE FUNCTION public._grow_send(p_run uuid, p_by uuid) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE r grow_run_table;
BEGIN
  UPDATE grow_run_table SET state = 'sent', decided_by = p_by, by_itself = p_by IS NULL, decided_at = now() WHERE run_id = p_run AND state = 'waiting' RETURNING * INTO r;
  IF NOT FOUND THEN RETURN false; END IF;
  INSERT INTO notification_table (users_id, kind, once_key, facts) SELECT t.users_id, 'grow', 'grow:' || r.run_id, t.facts || jsonb_build_object('play', r.play) FROM grow_told_table t WHERE t.run_id = r.run_id AND t.told
  ON CONFLICT (users_id, once_key) DO NOTHING;
  RETURN true;
END $f$;

-- Once a day. A play that runs by itself goes back to asking when those it told came back no more than those it left out.
CREATE FUNCTION public._grow_round() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE p grow_play_table; v_run uuid; v_n int; v_held int; x jsonb; v_made int := 0;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('grow_round')) THEN RETURN '{"status": "Grow.busy"}'; END IF;
  DELETE FROM grow_run_table WHERE made_at < now() - interval '90 days';
  UPDATE grow_run_table SET state = 'late', decided_at = now() WHERE state = 'waiting' AND made_at < now() - interval '2 days';
  FOR p IN SELECT * FROM grow_play_table WHERE mode <> 'off' ORDER BY play LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM grow_run_table WHERE play = p.play AND (state = 'waiting' OR made_at > now() - interval '20 hours'));
    IF p.mode = 'auto' THEN
      x := _grow_result(p.play);
      IF (x ->> 'told')::int >= 100 AND (x ->> 'held')::int >= 10 AND (x ->> 'told_back')::numeric / (x ->> 'told')::int <= (x ->> 'held_back')::numeric / (x ->> 'held')::int THEN
        UPDATE grow_play_table SET mode = 'ask', note = 'no_help', changed_by = NULL, changed_at = now() WHERE play = p.play; p.mode := 'ask';
      END IF;
    END IF;
    INSERT INTO grow_run_table (play, people, held) VALUES (p.play, 0, 0) RETURNING run_id INTO v_run;
    -- Fewer than twenty people says nothing about a difference, so nobody is left out.
    INSERT INTO grow_told_table (run_id, users_id, told, facts) SELECT v_run, w.users_id, count(*) OVER () < 20 OR row_number() OVER () % 10 <> 0, w.facts FROM _grow_who(p.play, p.per_day) w;
    SELECT count(*) FILTER (WHERE told), count(*) FILTER (WHERE NOT told) INTO v_n, v_held FROM grow_told_table WHERE run_id = v_run;
    IF v_n = 0 THEN DELETE FROM grow_run_table WHERE run_id = v_run; CONTINUE; END IF;
    UPDATE grow_run_table SET people = v_n, held = v_held WHERE run_id = v_run;
    IF p.mode = 'auto' THEN PERFORM _grow_send(v_run, NULL); END IF;
    v_made := v_made + 1;
  END LOOP;
  RETURN jsonb_build_object('status', 'Grow.ok', 'made', v_made);
END $f$;

CREATE FUNCTION public.grow_decide(p_run uuid, p_yes boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Grow.not_allowed"}'; END IF;
  IF p_yes THEN
    IF NOT _grow_send(p_run, auth.uid()) THEN RETURN '{"status": "Grow.gone"}'; END IF;
  ELSE
    UPDATE grow_run_table SET state = 'no', decided_by = auth.uid(), decided_at = now() WHERE run_id = p_run AND state = 'waiting';
    IF NOT FOUND THEN RETURN '{"status": "Grow.gone"}'; END IF;
  END IF;
  RETURN '{"status": "Grow.ok"}';
END $f$;
CREATE FUNCTION public.grow_mode(p_play text, p_mode text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Grow.not_allowed"}'; END IF;
  IF p_mode IS NULL OR p_mode NOT IN ('off', 'ask', 'auto') THEN RETURN '{"status": "Grow.bad_mode"}'; END IF;
  UPDATE grow_play_table SET mode = p_mode, note = NULL, changed_by = auth.uid(), changed_at = now() WHERE play = p_play;
  IF NOT FOUND THEN RETURN '{"status": "Grow.gone"}'; END IF;
  IF p_mode = 'off' THEN UPDATE grow_run_table SET state = 'no', decided_by = auth.uid(), decided_at = now() WHERE play = p_play AND state = 'waiting'; END IF;
  RETURN '{"status": "Grow.ok"}';
END $f$;

-- The whole desk in one answer: numbers only, never who.
CREATE FUNCTION public.grow_desk() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _may('numbers') THEN RETURN '{"status": "Grow.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Grow.ok',
    'plays', (SELECT jsonb_agg(jsonb_build_object('play', p.play, 'mode', p.mode, 'note', p.note, 'result', _grow_result(p.play),
        'waiting', (SELECT jsonb_build_object('run', r.run_id, 'people', r.people, 'held', r.held, 'at', r.made_at) FROM grow_run_table r WHERE r.play = p.play AND r.state = 'waiting'),
        'last', (SELECT jsonb_build_object('people', r.people, 'at', r.decided_at, 'by_itself', r.by_itself) FROM grow_run_table r WHERE r.play = p.play AND r.state = 'sent' ORDER BY r.decided_at DESC LIMIT 1)) ORDER BY p.play) FROM grow_play_table p),
    'links', coalesce((SELECT jsonb_agg(jsonb_build_object('slug', l.slug, 'name', l.name, 'goes', l.goes, 'at', l.made_at,
        'opens', coalesce((SELECT sum(o.opens) FROM grow_open_table o WHERE o.slug = l.slug), 0), 'people', c.people, 'accounts', c.accounts, 'played', c.played, 'back', c.back) ORDER BY l.made_at DESC)
      FROM (SELECT * FROM grow_link_table WHERE ended_at IS NULL ORDER BY made_at DESC LIMIT 50) l,
        LATERAL (SELECT count(*) AS people, count(*) FILTER (WHERE NOT f.guest) AS accounts, count(*) FILTER (WHERE _grow_active(f.users_id, f.came_at - interval '1 day', now())) AS played,
          count(*) FILTER (WHERE _grow_active(f.users_id, f.came_at + interval '20 hours', now())) AS back FROM grow_from_table f WHERE f.slug = l.slug) c), '[]'),
    'said', coalesce((SELECT jsonb_object_agg(kind, n) FROM (SELECT kind, count(*) AS n FROM tell_us_table WHERE created_at > now() - interval '7 days' GROUP BY kind) k), '{}'));
END $f$;

REVOKE ALL ON FUNCTION public._grow_active(uuid, timestamptz, timestamptz), public._grow_who(text, int), public._grow_result(text), public._grow_send(uuid, uuid), public._grow_round() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.grow_open(text), public.grow_came(text), public.grow_link_save(text, text, text), public.grow_decide(uuid, boolean), public.grow_mode(text, text), public.grow_desk() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.grow_open(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.grow_came(text), public.grow_link_save(text, text, text), public.grow_decide(uuid, boolean), public.grow_mode(text, text), public.grow_desk() TO authenticated;
-- 16:30 in London winter time is 17:30 in Lagos: people are off work, and staff can still answer the same evening.
SELECT cron.schedule('grow-round', '30 16 * * *', 'SELECT public._grow_round()');
NOTIFY pgrst, 'reload schema';
COMMIT;
