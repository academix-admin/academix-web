-- _hosts_01 TEST (dry run): rolled back.
BEGIN;
CREATE TABLE IF NOT EXISTS public.share_group_table (
  share_group_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  share_group_owner uuid NOT NULL,
  share_group_name text NOT NULL CHECK (char_length(share_group_name) BETWEEN 3 AND 60),
  share_group_code text NOT NULL UNIQUE,
  share_group_created_at timestamptz NOT NULL DEFAULT now(),
  share_group_closed_at timestamptz
);
CREATE TABLE IF NOT EXISTS public.share_group_member_table (
  share_group_id uuid NOT NULL REFERENCES public.share_group_table(share_group_id),
  users_id uuid NOT NULL,
  joined_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (share_group_id, users_id)
);
CREATE INDEX IF NOT EXISTS share_group_member_user_idx ON public.share_group_member_table (users_id);
ALTER TABLE public.share_quiz_table ADD COLUMN IF NOT EXISTS share_group_id uuid REFERENCES public.share_group_table(share_group_id);
CREATE INDEX IF NOT EXISTS share_quiz_group_idx ON public.share_quiz_table (share_group_id) WHERE share_group_id IS NOT NULL;
ALTER TABLE public.share_group_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.share_group_member_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.share_group_table, public.share_group_member_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._share_group_code()
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
-- _hosts_01: an 8-letter join code that no group uses yet (the shared quiz's alphabet).
DECLARE v_alphabet constant text := 'abcdefghjkmnpqrstuvwxyz23456789'; v_code text;
BEGIN
  LOOP
    SELECT string_agg(substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1), '') INTO v_code FROM generate_series(1, 8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.share_group_table WHERE share_group_code = v_code);
  END LOOP;
  RETURN v_code;
END;
$function$;

DROP FUNCTION IF EXISTS public.share_create_quiz(text, jsonb, integer);
CREATE OR REPLACE FUNCTION public.share_create_quiz(p_title text, p_questions jsonb, p_seconds integer DEFAULT 20, p_group_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_title text := btrim(coalesce(p_title, ''));
  v_quiz uuid;
  v_code text;
  v_q jsonb;
  v_o jsonb;
  v_qid uuid;
  v_qpos int := 0;
  v_opos int;
  v_right int;
BEGIN
  IF v_uid IS NULL OR public.is_guest()
     OR NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid) THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  IF (SELECT count(*) FROM public.share_quiz_table
       WHERE share_quiz_owner = v_uid AND share_quiz_created_at > now() - interval '1 day') >= 10 THEN
    RAISE EXCEPTION 'share_quiz_limit';
  END IF;

  -- _hosts_01: a quiz for a group is made by the group's owner.
  IF p_group_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.share_group_table WHERE share_group_id = p_group_id AND share_group_owner = v_uid AND share_group_closed_at IS NULL) THEN
    RAISE EXCEPTION 'share_group_not_yours';
  END IF;
  -- Check everything before writing anything.
  IF char_length(v_title) NOT BETWEEN 3 AND 80
     OR coalesce(p_seconds, 0) NOT BETWEEN 10 AND 60
     OR jsonb_typeof(p_questions) IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_questions) NOT BETWEEN 5 AND 10 THEN
    RAISE EXCEPTION 'share_invalid_quiz';
  END IF;
  FOR v_q IN SELECT * FROM jsonb_array_elements(p_questions) LOOP
    IF char_length(btrim(coalesce(v_q ->> 'body', ''))) NOT BETWEEN 1 AND 160
       OR jsonb_typeof(v_q -> 'options') IS DISTINCT FROM 'array'
       OR jsonb_array_length(v_q -> 'options') NOT BETWEEN 2 AND 4 THEN
      RAISE EXCEPTION 'share_invalid_quiz';
    END IF;
    v_right := 0;
    FOR v_o IN SELECT * FROM jsonb_array_elements(v_q -> 'options') LOOP
      IF char_length(btrim(coalesce(v_o ->> 'body', ''))) NOT BETWEEN 1 AND 80 THEN
        RAISE EXCEPTION 'share_invalid_quiz';
      END IF;
      IF coalesce((v_o ->> 'correct')::boolean, false) THEN v_right := v_right + 1; END IF;
    END LOOP;
    IF v_right <> 1 THEN
      RAISE EXCEPTION 'share_invalid_quiz';
    END IF;
  END LOOP;

  v_code := public._share_new_code();
  INSERT INTO public.share_quiz_table (share_quiz_code, share_quiz_owner, share_quiz_title, share_quiz_seconds, share_group_id)
  VALUES (v_code, v_uid, v_title, p_seconds, p_group_id)
  RETURNING share_quiz_id INTO v_quiz;

  FOR v_q IN SELECT * FROM jsonb_array_elements(p_questions) LOOP
    v_qpos := v_qpos + 1;
    INSERT INTO public.share_question_table (share_quiz_id, share_question_position, share_question_body)
    VALUES (v_quiz, v_qpos, btrim(v_q ->> 'body'))
    RETURNING share_question_id INTO v_qid;
    v_opos := 0;
    FOR v_o IN SELECT * FROM jsonb_array_elements(v_q -> 'options') LOOP
      v_opos := v_opos + 1;
      INSERT INTO public.share_option_table (share_question_id, share_option_position, share_option_body, share_option_is_correct)
      VALUES (v_qid, v_opos, btrim(v_o ->> 'body'), coalesce((v_o ->> 'correct')::boolean, false));
    END LOOP;
  END LOOP;

  RETURN jsonb_build_object('quiz_id', v_quiz, 'code', v_code);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_start(p_code text, p_name text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_guest boolean := public.is_guest();
  v_quiz public.share_quiz_table;
  v_attempt public.share_attempt_table;
  v_name text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  IF v_quiz.share_quiz_owner = v_uid THEN
    RAISE EXCEPTION 'share_own_quiz';
  END IF;

  SELECT * INTO v_attempt FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid
   FOR UPDATE;
  IF FOUND THEN
    IF v_attempt.share_attempt_done IS NOT NULL THEN
      RAISE EXCEPTION 'share_already_played';
    END IF;
    -- Resume where they were; the clock of the current question keeps running.
  ELSE
    IF v_quiz.share_quiz_status <> 'open' THEN
      RAISE EXCEPTION 'share_closed';
    END IF;
    IF v_guest THEN
      v_name := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
      IF char_length(v_name) NOT BETWEEN 2 AND 24 OR v_name !~ '^[[:alnum:] ._''-]+$' THEN
        RAISE EXCEPTION 'share_name_invalid';
      END IF;
    ELSE
      SELECT users_username INTO v_name FROM public.users_table WHERE users_id = v_uid;
      IF v_name IS NULL THEN
        RAISE EXCEPTION 'share_sign_up_required';
      END IF;
    END IF;

    INSERT INTO public.share_attempt_table
      (share_quiz_id, share_attempt_player, share_attempt_name, share_attempt_guest, share_attempt_order, share_attempt_served)
    VALUES (
      v_quiz.share_quiz_id, v_uid, v_name, v_guest,
      (SELECT array_agg(share_question_id ORDER BY random()) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id),
      now())
    RETURNING * INTO v_attempt;
    UPDATE public.share_quiz_table SET share_quiz_plays = share_quiz_plays + 1 WHERE share_quiz_id = v_quiz.share_quiz_id;
    -- _hosts_01: playing a group's quiz makes you a member of the group.
    IF v_quiz.share_group_id IS NOT NULL THEN
      INSERT INTO public.share_group_member_table (share_group_id, users_id) VALUES (v_quiz.share_group_id, v_uid)
      ON CONFLICT DO NOTHING;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'attempt_id', v_attempt.share_attempt_id,
    'index', v_attempt.share_attempt_index,
    'total', cardinality(v_attempt.share_attempt_order),
    'seconds', v_quiz.share_quiz_seconds,
    'served_at', v_attempt.share_attempt_served,
    'question', public._share_question_json(v_attempt));
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_group_create(p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: a named group (Class 3B, Youth Fellowship) for anyone with an account; 20 at most.
DECLARE v_uid uuid := auth.uid(); v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'); v_id uuid; v_code text;
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  IF char_length(v_name) NOT BETWEEN 3 AND 60 THEN RETURN jsonb_build_object('status', 'Group.name_length'); END IF;
  IF (SELECT count(*) FROM public.share_group_table WHERE share_group_owner = v_uid AND share_group_closed_at IS NULL) >= 20 THEN
    RETURN jsonb_build_object('status', 'Group.limit');
  END IF;
  v_code := public._share_group_code();
  INSERT INTO public.share_group_table (share_group_owner, share_group_name, share_group_code) VALUES (v_uid, v_name, v_code)
  RETURNING share_group_id INTO v_id;
  RETURN jsonb_build_object('status', 'Group.created', 'group_id', v_id, 'code', v_code);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_group_join(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: join a group by its code (a guest too: the temporary account keeps the place on sign-up).
DECLARE v_uid uuid := auth.uid(); v_g public.share_group_table;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  SELECT * INTO v_g FROM public.share_group_table WHERE share_group_code = lower(btrim(coalesce(p_code, ''))) AND share_group_closed_at IS NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Group.not_found'); END IF;
  IF v_g.share_group_owner = v_uid THEN RETURN jsonb_build_object('status', 'Group.owner', 'group_id', v_g.share_group_id); END IF;
  INSERT INTO public.share_group_member_table (share_group_id, users_id) VALUES (v_g.share_group_id, v_uid) ON CONFLICT DO NOTHING;
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Group.joined' ELSE 'Group.already' END, 'group_id', v_g.share_group_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_group_leave(p_group_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: a member leaves; the owner closes the group instead (its quizzes and scores stay).
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  IF EXISTS (SELECT 1 FROM public.share_group_table WHERE share_group_id = p_group_id AND share_group_owner = v_uid) THEN
    UPDATE public.share_group_table SET share_group_closed_at = now() WHERE share_group_id = p_group_id AND share_group_closed_at IS NULL;
    RETURN jsonb_build_object('status', 'Group.closed');
  END IF;
  DELETE FROM public.share_group_member_table WHERE share_group_id = p_group_id AND users_id = v_uid;
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Group.left' ELSE 'Group.not_member' END);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_my_groups()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: the groups you run and the groups you are in, newest activity first.
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  RETURN jsonb_build_object('status', 'Group.list', 'groups', COALESCE((
    SELECT jsonb_agg(x.g ORDER BY x.at DESC) FROM (
      SELECT jsonb_build_object(
               'group_id', g.share_group_id, 'name', g.share_group_name, 'code', CASE WHEN g.share_group_owner = v_uid THEN g.share_group_code END,
               'mine', g.share_group_owner = v_uid,
               'members', (SELECT count(*) FROM public.share_group_member_table m WHERE m.share_group_id = g.share_group_id),
               'quizzes', (SELECT count(*) FROM public.share_quiz_table q WHERE q.share_group_id = g.share_group_id AND q.share_quiz_status <> 'hidden'),
               'host', public.get_user_fields(g.share_group_owner, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])) AS g,
             GREATEST(g.share_group_created_at, COALESCE((SELECT max(q.share_quiz_created_at) FROM public.share_quiz_table q WHERE q.share_group_id = g.share_group_id), g.share_group_created_at)) AS at
      FROM public.share_group_table g
      WHERE g.share_group_closed_at IS NULL
        AND (g.share_group_owner = v_uid OR EXISTS (SELECT 1 FROM public.share_group_member_table m WHERE m.share_group_id = g.share_group_id AND m.users_id = v_uid))
    ) x), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_group_get(p_group_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: a group for its owner and members: its quizzes (newest first) and the leaderboard over all
-- of them (right answers, then less time). Others see only that it exists.
DECLARE v_uid uuid := auth.uid(); v_g public.share_group_table; v_mine boolean;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  SELECT * INTO v_g FROM public.share_group_table WHERE share_group_id = p_group_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Group.not_found'); END IF;
  v_mine := v_g.share_group_owner = v_uid;
  IF NOT v_mine AND NOT EXISTS (SELECT 1 FROM public.share_group_member_table WHERE share_group_id = p_group_id AND users_id = v_uid) THEN
    RETURN jsonb_build_object('status', 'Group.not_member', 'name', v_g.share_group_name);
  END IF;
  RETURN jsonb_build_object(
    'status', 'Group.ok', 'group_id', v_g.share_group_id, 'name', v_g.share_group_name, 'mine', v_mine,
    'code', CASE WHEN v_mine THEN v_g.share_group_code END, 'closed', v_g.share_group_closed_at IS NOT NULL,
    'host', public.get_user_fields(v_g.share_group_owner, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
    'members', (SELECT count(*) FROM public.share_group_member_table WHERE share_group_id = p_group_id),
    'quizzes', COALESCE((SELECT jsonb_agg(jsonb_build_object('quiz_id', q.share_quiz_id, 'code', q.share_quiz_code, 'title', q.share_quiz_title,
                    'status', q.share_quiz_status, 'plays', q.share_quiz_plays, 'created_at', q.share_quiz_created_at,
                    'played', EXISTS (SELECT 1 FROM public.share_attempt_table a WHERE a.share_quiz_id = q.share_quiz_id AND a.share_attempt_player = v_uid AND a.share_attempt_done IS NOT NULL))
                  ORDER BY q.share_quiz_created_at DESC)
                FROM public.share_quiz_table q WHERE q.share_group_id = p_group_id AND q.share_quiz_status <> 'hidden'), '[]'::jsonb),
    'leaderboard', COALESCE((SELECT jsonb_agg(jsonb_build_object('rank', r.rnk, 'name', r.name, 'right', r.right_n, 'ms', r.ms, 'played', r.played, 'you', r.player = v_uid) ORDER BY r.rnk)
                FROM (SELECT a.share_attempt_player AS player, max(a.share_attempt_name) AS name, sum(a.share_attempt_correct)::int AS right_n,
                             sum(a.share_attempt_ms)::bigint AS ms, count(*)::int AS played,
                             rank() OVER (ORDER BY sum(a.share_attempt_correct) DESC, sum(a.share_attempt_ms) ASC) AS rnk
                      FROM public.share_attempt_table a JOIN public.share_quiz_table q ON q.share_quiz_id = a.share_quiz_id
                      WHERE q.share_group_id = p_group_id AND a.share_attempt_done IS NOT NULL
                      GROUP BY a.share_attempt_player) r
                WHERE r.rnk <= 50 OR r.player = v_uid), '[]'::jsonb));
END;
$function$;

REVOKE ALL ON FUNCTION public._share_group_code() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.share_create_quiz(text, jsonb, integer, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_create_quiz(text, jsonb, integer, uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.share_group_create(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_group_create(text) TO authenticated;
REVOKE ALL ON FUNCTION public.share_group_join(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_group_join(text) TO authenticated;
REVOKE ALL ON FUNCTION public.share_group_leave(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_group_leave(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.share_my_groups() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_my_groups() TO authenticated;
REVOKE ALL ON FUNCTION public.share_group_get(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_group_get(uuid) TO authenticated;

DO $test$
DECLARE v_host uuid; v_kid uuid; v_other uuid; r jsonb; v_gid uuid; v_gcode text; q jsonb; v_qcode text; v_att uuid; s jsonb; i int;
        v_questions jsonb := (SELECT jsonb_agg(jsonb_build_object('body', 'Question ' || n || '?', 'options',
                               jsonb_build_array(jsonb_build_object('body', 'Right', 'correct', true), jsonb_build_object('body', 'Wrong', 'correct', false))))
                              FROM generate_series(1, 5) n);
BEGIN
  SELECT users_id INTO v_host FROM public.users_table ORDER BY users_created_at LIMIT 1;
  SELECT users_id INTO v_kid FROM public.users_table WHERE users_id <> v_host ORDER BY users_created_at LIMIT 1;
  SELECT users_id INTO v_other FROM public.users_table WHERE users_id NOT IN (v_host, v_kid) ORDER BY users_created_at LIMIT 1;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_host, 'role', 'authenticated')::text, true);
  IF share_group_create('ab')->>'status' <> 'Group.name_length' THEN RAISE EXCEPTION 'TEST: short name'; END IF;
  r := share_group_create('Class  3B'); v_gid := (r->>'group_id')::uuid; v_gcode := r->>'code';
  IF r->>'status' <> 'Group.created' THEN RAISE EXCEPTION 'TEST: create %', r; END IF;
  q := share_create_quiz('Week one', v_questions, 20, v_gid); v_qcode := q->>'code';
  -- the old three-argument call still works (no group)
  IF share_create_quiz('Just me', v_questions, 20)->>'code' IS NULL THEN RAISE EXCEPTION 'TEST: old call'; END IF;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_kid, 'role', 'authenticated')::text, true);
  BEGIN PERFORM share_create_quiz('Not mine', v_questions, 20, v_gid); RAISE EXCEPTION 'TEST: made a quiz in another group';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'share_group_not_yours' THEN RAISE; END IF; END;
  IF share_group_get(v_gid)->>'status' <> 'Group.not_member' THEN RAISE EXCEPTION 'TEST: a stranger saw the group'; END IF;
  -- playing the group's quiz joins the group
  s := share_start(v_qcode, NULL); v_att := (s->>'attempt_id')::uuid;
  UPDATE share_attempt_table SET share_attempt_done = now(), share_attempt_correct = 4, share_attempt_ms = 31000 WHERE share_attempt_id = v_att;
  r := share_group_get(v_gid);
  IF r->>'status' <> 'Group.ok' OR (r->>'members')::int <> 1 OR jsonb_array_length(r->'leaderboard') <> 1 OR (r->'leaderboard'->0->>'right')::int <> 4 THEN RAISE EXCEPTION 'TEST: board %', r; END IF;
  IF r->>'code' IS NOT NULL THEN RAISE EXCEPTION 'TEST: a member saw the join code'; END IF;
  IF jsonb_array_length(share_my_groups()->'groups') <> 1 THEN RAISE EXCEPTION 'TEST: my groups'; END IF;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_other, 'role', 'authenticated')::text, true);
  IF share_group_join(v_gcode)->>'status' <> 'Group.joined' THEN RAISE EXCEPTION 'TEST: join'; END IF;
  IF share_group_join(v_gcode)->>'status' <> 'Group.already' THEN RAISE EXCEPTION 'TEST: join twice'; END IF;
  IF share_group_leave(v_gid)->>'status' <> 'Group.left' THEN RAISE EXCEPTION 'TEST: leave'; END IF;

  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_host, 'role', 'authenticated')::text, true);
  r := share_group_get(v_gid);
  IF NOT (r->>'mine')::boolean OR r->>'code' <> v_gcode OR jsonb_array_length(r->'quizzes') <> 1 THEN RAISE EXCEPTION 'TEST: owner view %', r; END IF;
  IF share_group_leave(v_gid)->>'status' <> 'Group.closed' THEN RAISE EXCEPTION 'TEST: close'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK group=created,joined-by-play,joined-by-code,left,closed board=1 old_call=ok';
END
$test$;
ROLLBACK;
