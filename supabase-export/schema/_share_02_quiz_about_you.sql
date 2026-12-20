-- Share loop S2 (ACADEMIX_PLAN Part VIII §10, §10.5): the quiz about yourself, on the server. No money.
--
-- A signed-in person makes a quiz about themselves (5-10 questions, 2-4 choices, one right answer)
-- and shares its link (/q/<code>). Anyone opens it; playing needs a session, a guest one (anonymous
-- sign-in) is enough. Every answer is marked here; the right answers never leave the server while the
-- quiz is open. Questions are served one at a time with a time limit kept by the server, and each
-- person plays a quiz once. Finishing sends a Realtime broadcast on topic `share:<code>`, so open
-- leaderboards update without polling.
--
-- Tables are closed to clients (RLS on, no permissive policy, grants revoked, `ax_no_guests`); the
-- share_* functions (SECURITY DEFINER) are the only way in. Guests may call share_* (S1 gate), and
-- share_create_quiz / share_close_quiz / share_my_quizzes refuse them.
--
-- Error messages the apps map to text: share_sign_up_required, share_invalid_quiz, share_quiz_limit,
-- share_not_found, share_closed, share_own_quiz, share_already_played, share_name_invalid,
-- share_bad_answer, share_not_owner, share_review_locked.
--
-- Rollback: _share_02_quiz_about_you.rollback.sql.

-- ---------------------------------------------------------------- CHECK (read only)
SELECT to_regprocedure('realtime.send(jsonb,text,text,boolean)') IS NOT NULL AS has_realtime_send,
       to_regprocedure('public.is_guest()') IS NOT NULL AS has_is_guest,
       to_regclass('public.share_quiz_table') IS NULL AS name_free;

-- ---------------------------------------------------------------- APPLY
BEGIN;

CREATE TABLE public.share_quiz_table (
  share_quiz_id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  share_quiz_code       text NOT NULL UNIQUE,
  share_quiz_owner      uuid NOT NULL REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  share_quiz_title      text NOT NULL CHECK (char_length(share_quiz_title) BETWEEN 3 AND 80),
  share_quiz_cover      text,
  share_quiz_seconds    smallint NOT NULL DEFAULT 20 CHECK (share_quiz_seconds BETWEEN 10 AND 60),
  -- open: playable; closed: finished by the maker, answers may be reviewed; hidden: removed (moderation)
  share_quiz_status     text NOT NULL DEFAULT 'open' CHECK (share_quiz_status IN ('open', 'closed', 'hidden')),
  share_quiz_plays      integer NOT NULL DEFAULT 0,
  share_quiz_created_at timestamptz NOT NULL DEFAULT now(),
  share_quiz_closed_at  timestamptz
);
CREATE INDEX share_quiz_owner_idx ON public.share_quiz_table (share_quiz_owner, share_quiz_created_at DESC);

CREATE TABLE public.share_question_table (
  share_question_id       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  share_quiz_id           uuid NOT NULL REFERENCES public.share_quiz_table (share_quiz_id) ON DELETE CASCADE,
  share_question_position smallint NOT NULL,
  share_question_body     text NOT NULL CHECK (char_length(share_question_body) BETWEEN 1 AND 160),
  UNIQUE (share_quiz_id, share_question_position)
);

CREATE TABLE public.share_option_table (
  share_option_id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  share_question_id       uuid NOT NULL REFERENCES public.share_question_table (share_question_id) ON DELETE CASCADE,
  share_option_position   smallint NOT NULL,
  share_option_body       text NOT NULL CHECK (char_length(share_option_body) BETWEEN 1 AND 80),
  share_option_is_correct boolean NOT NULL DEFAULT false,
  UNIQUE (share_question_id, share_option_position)
);

-- One attempt per person per quiz. The player is auth.uid(): a guest's anonymous user or a real account
-- (no foreign key, so a guest's attempt outlives a cleaned-up guest user).
CREATE TABLE public.share_attempt_table (
  share_attempt_id      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  share_quiz_id         uuid NOT NULL REFERENCES public.share_quiz_table (share_quiz_id) ON DELETE CASCADE,
  share_attempt_player  uuid NOT NULL,
  share_attempt_name    text NOT NULL,
  share_attempt_guest   boolean NOT NULL,
  share_attempt_order   uuid[] NOT NULL,
  share_attempt_index   smallint NOT NULL DEFAULT 0,
  share_attempt_served  timestamptz,
  share_attempt_correct smallint NOT NULL DEFAULT 0,
  share_attempt_ms      integer NOT NULL DEFAULT 0,
  share_attempt_started timestamptz NOT NULL DEFAULT now(),
  share_attempt_done    timestamptz,
  UNIQUE (share_quiz_id, share_attempt_player)
);
CREATE INDEX share_attempt_board_idx ON public.share_attempt_table
  (share_quiz_id, share_attempt_correct DESC, share_attempt_ms, share_attempt_done)
  WHERE share_attempt_done IS NOT NULL;
CREATE INDEX share_attempt_player_idx ON public.share_attempt_table (share_attempt_player);

CREATE TABLE public.share_answer_table (
  share_attempt_id   uuid NOT NULL REFERENCES public.share_attempt_table (share_attempt_id) ON DELETE CASCADE,
  share_question_id  uuid NOT NULL REFERENCES public.share_question_table (share_question_id) ON DELETE CASCADE,
  share_option_id    uuid REFERENCES public.share_option_table (share_option_id) ON DELETE CASCADE,
  share_answer_right boolean NOT NULL,
  share_answer_ms    integer NOT NULL,
  share_answer_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (share_attempt_id, share_question_id)
);

-- Closed to clients: only the functions below read and write these tables.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['share_quiz_table', 'share_question_table', 'share_option_table',
                           'share_attempt_table', 'share_answer_table']
  LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    EXECUTE format(
      'CREATE POLICY ax_no_guests ON public.%I AS RESTRICTIVE FOR ALL TO authenticated '
      'USING (NOT (SELECT public.is_guest())) WITH CHECK (NOT (SELECT public.is_guest()))', t);
  END LOOP;
END $$;

-- ------------------------------------------------------------------ helpers (not callable by clients)

-- A short link code: 8 characters with no look-alikes (no 0/o, 1/l/i).
CREATE OR REPLACE FUNCTION public._share_new_code()
 RETURNS text
 LANGUAGE plpgsql
 VOLATILE
 SET search_path = ''
AS $function$
DECLARE
  v_alphabet constant text := 'abcdefghjkmnpqrstuvwxyz23456789';
  v_code text;
BEGIN
  LOOP
    SELECT string_agg(substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1), '')
      INTO v_code FROM generate_series(1, 8);
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.share_quiz_table WHERE share_quiz_code = v_code);
  END LOOP;
  RETURN v_code;
END;
$function$;

-- The question at an attempt's current index, with its choices in an order fixed for this attempt.
CREATE OR REPLACE FUNCTION public._share_question_json(p_attempt public.share_attempt_table)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path = ''
AS $function$
  SELECT jsonb_build_object(
    'id', q.share_question_id,
    'body', q.share_question_body,
    'options', (
      SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body)
                       ORDER BY md5(p_attempt.share_attempt_id::text || o.share_option_id::text))
        FROM public.share_option_table o
       WHERE o.share_question_id = q.share_question_id))
    FROM public.share_question_table q
   WHERE q.share_question_id = p_attempt.share_attempt_order[p_attempt.share_attempt_index + 1];
$function$;

-- Place on the board: more right answers first, then less time, then who finished first.
CREATE OR REPLACE FUNCTION public._share_rank(p_attempt public.share_attempt_table)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path = ''
AS $function$
  SELECT 1 + count(*)::int
    FROM public.share_attempt_table a
   WHERE a.share_quiz_id = p_attempt.share_quiz_id
     AND a.share_attempt_done IS NOT NULL
     AND (a.share_attempt_correct > p_attempt.share_attempt_correct
          OR (a.share_attempt_correct = p_attempt.share_attempt_correct AND a.share_attempt_ms < p_attempt.share_attempt_ms)
          OR (a.share_attempt_correct = p_attempt.share_attempt_correct AND a.share_attempt_ms = p_attempt.share_attempt_ms
              AND a.share_attempt_done < p_attempt.share_attempt_done));
$function$;

REVOKE ALL ON FUNCTION public._share_new_code() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._share_question_json(public.share_attempt_table) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._share_rank(public.share_attempt_table) FROM PUBLIC, anon, authenticated;

-- ------------------------------------------------------------------ make a quiz (signed in only)

-- p_questions: [{ "body": "My favourite food?", "options": [{ "body": "Jollof", "correct": true }, ...] }, ...]
CREATE OR REPLACE FUNCTION public.share_create_quiz(p_title text, p_questions jsonb, p_seconds integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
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
  INSERT INTO public.share_quiz_table (share_quiz_code, share_quiz_owner, share_quiz_title, share_quiz_seconds)
  VALUES (v_code, v_uid, v_title, p_seconds)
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

-- ------------------------------------------------------------------ open a quiz by its link (anyone)

CREATE OR REPLACE FUNCTION public.share_get_quiz(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_attempt public.share_attempt_table;
  v_me jsonb := NULL;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  IF v_uid IS NOT NULL THEN
    SELECT * INTO v_attempt FROM public.share_attempt_table
     WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid;
    v_me := jsonb_build_object(
      'is_owner', v_quiz.share_quiz_owner = v_uid,
      'attempt', CASE WHEN v_attempt.share_attempt_id IS NULL THEN NULL ELSE jsonb_build_object(
        'attempt_id', v_attempt.share_attempt_id,
        'done', v_attempt.share_attempt_done IS NOT NULL,
        'correct', v_attempt.share_attempt_correct,
        'ms', v_attempt.share_attempt_ms,
        'rank', CASE WHEN v_attempt.share_attempt_done IS NULL THEN NULL ELSE public._share_rank(v_attempt) END)
      END);
  END IF;

  RETURN jsonb_build_object(
    'quiz_id', v_quiz.share_quiz_id,
    'code', v_quiz.share_quiz_code,
    'title', v_quiz.share_quiz_title,
    'cover', v_quiz.share_quiz_cover,
    'seconds', v_quiz.share_quiz_seconds,
    'status', v_quiz.share_quiz_status,
    'questions', (SELECT count(*) FROM public.share_question_table WHERE share_quiz_id = v_quiz.share_quiz_id),
    'plays', v_quiz.share_quiz_plays,
    'created_at', v_quiz.share_quiz_created_at,
    'owner', (SELECT jsonb_build_object('username', u.users_username, 'names', u.users_names, 'image', u.users_image)
                FROM public.users_table u WHERE u.users_id = v_quiz.share_quiz_owner),
    'me', v_me);
END;
$function$;

-- ------------------------------------------------------------------ play (guest or signed in)

CREATE OR REPLACE FUNCTION public.share_start(p_code text, p_name text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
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

-- p_option NULL = no answer (time ran out). An answer later than the limit (+3 s for the network) is
-- marked wrong. Returns the next question, or the result once the last one is answered.
CREATE OR REPLACE FUNCTION public.share_answer(p_attempt uuid, p_option uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_attempt public.share_attempt_table;
  v_quiz public.share_quiz_table;
  v_question uuid;
  v_limit_ms int;
  v_elapsed int;
  v_right boolean := false;
  v_rank int;
  v_players int;
BEGIN
  SELECT * INTO v_attempt FROM public.share_attempt_table WHERE share_attempt_id = p_attempt FOR UPDATE;
  IF NOT FOUND OR v_uid IS NULL OR v_attempt.share_attempt_player <> v_uid THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  IF v_attempt.share_attempt_done IS NOT NULL THEN
    RAISE EXCEPTION 'share_already_played';
  END IF;
  SELECT * INTO v_quiz FROM public.share_quiz_table WHERE share_quiz_id = v_attempt.share_quiz_id;

  v_question := v_attempt.share_attempt_order[v_attempt.share_attempt_index + 1];
  v_limit_ms := v_quiz.share_quiz_seconds * 1000;
  v_elapsed := greatest(0, floor(extract(epoch FROM now() - v_attempt.share_attempt_served) * 1000))::int;

  IF p_option IS NOT NULL THEN
    SELECT share_option_is_correct INTO v_right FROM public.share_option_table
     WHERE share_option_id = p_option AND share_question_id = v_question;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'share_bad_answer';
    END IF;
    IF v_elapsed > v_limit_ms + 3000 THEN
      v_right := false;
    END IF;
  END IF;

  INSERT INTO public.share_answer_table (share_attempt_id, share_question_id, share_option_id, share_answer_right, share_answer_ms)
  VALUES (v_attempt.share_attempt_id, v_question, p_option, v_right, least(v_elapsed, v_limit_ms));

  UPDATE public.share_attempt_table SET
    share_attempt_correct = share_attempt_correct + CASE WHEN v_right THEN 1 ELSE 0 END,
    share_attempt_ms = share_attempt_ms + least(v_elapsed, v_limit_ms),
    share_attempt_index = share_attempt_index + 1,
    share_attempt_served = now(),
    share_attempt_done = CASE WHEN share_attempt_index + 1 >= cardinality(share_attempt_order) THEN now() END
   WHERE share_attempt_id = v_attempt.share_attempt_id
  RETURNING * INTO v_attempt;

  IF v_attempt.share_attempt_done IS NULL THEN
    RETURN jsonb_build_object(
      'done', false,
      'index', v_attempt.share_attempt_index,
      'total', cardinality(v_attempt.share_attempt_order),
      'served_at', v_attempt.share_attempt_served,
      'question', public._share_question_json(v_attempt));
  END IF;

  v_rank := public._share_rank(v_attempt);
  SELECT count(*) INTO v_players FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_done IS NOT NULL;

  -- Tell open leaderboards. Never let a Realtime problem fail the answer.
  BEGIN
    PERFORM realtime.send(
      jsonb_build_object('code', v_quiz.share_quiz_code, 'players', v_players),
      'leaderboard', 'share:' || v_quiz.share_quiz_code, false);
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN jsonb_build_object(
    'done', true,
    'correct', v_attempt.share_attempt_correct,
    'total', cardinality(v_attempt.share_attempt_order),
    'ms', v_attempt.share_attempt_ms,
    'rank', v_rank,
    'players', v_players);
END;
$function$;

-- ------------------------------------------------------------------ the leaderboard (anyone)

CREATE OR REPLACE FUNCTION public.share_leaderboard(p_code text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_mine public.share_attempt_table;
  v_rows jsonb;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  SELECT coalesce(jsonb_agg(r ORDER BY (r ->> 'rank')::int), '[]'::jsonb) INTO v_rows
    FROM (
      SELECT jsonb_build_object(
               'rank', row_number() OVER (ORDER BY a.share_attempt_correct DESC, a.share_attempt_ms, a.share_attempt_done),
               'name', a.share_attempt_name,
               'guest', a.share_attempt_guest,
               'image', CASE WHEN a.share_attempt_guest THEN NULL ELSE u.users_image END,
               'correct', a.share_attempt_correct,
               'total', cardinality(a.share_attempt_order),
               'ms', a.share_attempt_ms,
               'is_me', a.share_attempt_player = v_uid) AS r
        FROM public.share_attempt_table a
        LEFT JOIN public.users_table u ON u.users_id = a.share_attempt_player AND NOT a.share_attempt_guest
       WHERE a.share_quiz_id = v_quiz.share_quiz_id AND a.share_attempt_done IS NOT NULL
       ORDER BY a.share_attempt_correct DESC, a.share_attempt_ms, a.share_attempt_done
       LIMIT greatest(1, least(coalesce(p_limit, 20), 100))
    ) s;

  IF v_uid IS NOT NULL THEN
    SELECT * INTO v_mine FROM public.share_attempt_table
     WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid AND share_attempt_done IS NOT NULL;
  END IF;

  RETURN jsonb_build_object(
    'code', v_quiz.share_quiz_code,
    'title', v_quiz.share_quiz_title,
    'status', v_quiz.share_quiz_status,
    'players', (SELECT count(*) FROM public.share_attempt_table
                 WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_done IS NOT NULL),
    'rows', v_rows,
    'me', CASE WHEN v_mine.share_attempt_id IS NULL THEN NULL ELSE jsonb_build_object(
      'rank', public._share_rank(v_mine),
      'correct', v_mine.share_attempt_correct,
      'total', cardinality(v_mine.share_attempt_order),
      'ms', v_mine.share_attempt_ms) END);
END;
$function$;

-- ------------------------------------------------------------------ the maker's controls

CREATE OR REPLACE FUNCTION public.share_close_quiz(p_quiz_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  UPDATE public.share_quiz_table
     SET share_quiz_status = 'closed', share_quiz_closed_at = now()
   WHERE share_quiz_id = p_quiz_id AND share_quiz_owner = v_uid AND share_quiz_status = 'open';
  IF NOT FOUND THEN
    IF EXISTS (SELECT 1 FROM public.share_quiz_table WHERE share_quiz_id = p_quiz_id AND share_quiz_owner = v_uid) THEN
      RAISE EXCEPTION 'share_closed';
    END IF;
    RAISE EXCEPTION 'share_not_owner';
  END IF;
  RETURN jsonb_build_object('quiz_id', p_quiz_id, 'status', 'closed');
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_my_quizzes()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
             'quiz_id', q.share_quiz_id,
             'code', q.share_quiz_code,
             'title', q.share_quiz_title,
             'status', q.share_quiz_status,
             'plays', q.share_quiz_plays,
             'created_at', q.share_quiz_created_at)
           ORDER BY q.share_quiz_created_at DESC)
      FROM public.share_quiz_table q
     WHERE q.share_quiz_owner = v_uid AND q.share_quiz_status <> 'hidden'), '[]'::jsonb);
END;
$function$;

-- After the maker closes the quiz: each question with its right answer and the caller's choice.
-- Only the maker and people who played may see it.
CREATE OR REPLACE FUNCTION public.share_review(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path = ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_attempt uuid;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND OR v_uid IS NULL THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  SELECT share_attempt_id INTO v_attempt FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid AND share_attempt_done IS NOT NULL;
  IF v_quiz.share_quiz_owner <> v_uid AND (v_quiz.share_quiz_status <> 'closed' OR v_attempt IS NULL) THEN
    RAISE EXCEPTION 'share_review_locked';
  END IF;

  RETURN (
    SELECT jsonb_agg(jsonb_build_object(
             'body', q.share_question_body,
             'options', (SELECT jsonb_agg(jsonb_build_object('id', o.share_option_id, 'body', o.share_option_body,
                                                             'correct', o.share_option_is_correct)
                                          ORDER BY o.share_option_position)
                           FROM public.share_option_table o WHERE o.share_question_id = q.share_question_id),
             'chosen', (SELECT a.share_option_id FROM public.share_answer_table a
                         WHERE a.share_attempt_id = v_attempt AND a.share_question_id = q.share_question_id))
           ORDER BY q.share_question_position)
      FROM public.share_question_table q
     WHERE q.share_quiz_id = v_quiz.share_quiz_id);
END;
$function$;

-- ------------------------------------------------------------------ who may call what
REVOKE ALL ON FUNCTION public.share_create_quiz(text, jsonb, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.share_get_quiz(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.share_start(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.share_answer(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.share_leaderboard(text, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.share_close_quiz(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.share_my_quizzes() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.share_review(text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.share_create_quiz(text, jsonb, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_get_quiz(text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_start(text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_answer(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_leaderboard(text, integer) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_close_quiz(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_my_quizzes() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_review(text) TO authenticated, service_role;

COMMIT;

NOTIFY pgrst, 'reload schema';
