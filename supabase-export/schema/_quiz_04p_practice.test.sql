-- _quiz_04p TEST (dry run).
BEGIN;

-- ── The practice bank ────────────────────────────────────────────────────────────────────────────
ALTER TABLE public.questions_table ADD COLUMN IF NOT EXISTS questions_bank text NOT NULL DEFAULT 'paid';
ALTER TABLE public.questions_table ADD CONSTRAINT questions_bank_check CHECK (questions_bank IN ('paid', 'practice'));

-- One way only: a question that has been in practice (its answer seen by anyone) never goes back.
CREATE OR REPLACE FUNCTION public.quiz_bank_one_way()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF OLD.questions_bank = 'practice' AND NEW.questions_bank IS DISTINCT FROM 'practice' THEN
    RAISE EXCEPTION 'quiz_bank_one_way: a practice question never goes back into paid games' USING errcode = '42501';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public.quiz_bank_one_way() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS quiz_bank_one_way ON public.questions_table;
CREATE TRIGGER quiz_bank_one_way BEFORE UPDATE OF questions_bank ON public.questions_table
  FOR EACH ROW EXECUTE FUNCTION public.quiz_bank_one_way();

-- ── Practice rounds (accounts) ───────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.practice_round_table (
  practice_round_id uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id          uuid        NOT NULL,
  topics_id         uuid        NOT NULL,
  questions         uuid[]      NOT NULL,
  locale            text        NOT NULL DEFAULT 'en',
  started_at        timestamptz NOT NULL DEFAULT now(),
  finished_at       timestamptz,
  answered          int         NOT NULL DEFAULT 0,
  correct           int         NOT NULL DEFAULT 0,
  time_ms           bigint      NOT NULL DEFAULT 0,
  best_run          int         NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS practice_round_user_idx ON public.practice_round_table (users_id, started_at DESC);
CREATE TABLE IF NOT EXISTS public.practice_answer_table (
  practice_round_id uuid        NOT NULL REFERENCES public.practice_round_table (practice_round_id) ON DELETE CASCADE,
  position          int         NOT NULL,
  questions_id      uuid        NOT NULL,
  served_at         timestamptz NOT NULL DEFAULT clock_timestamp(),
  answered_at       timestamptz,
  correct           boolean,
  chosen            jsonb,
  signals           jsonb,
  PRIMARY KEY (practice_round_id, position)
);
ALTER TABLE public.practice_round_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.practice_answer_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.practice_round_table FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.practice_answer_table FROM PUBLIC, anon, authenticated;

-- What a person may practise on a topic: the practice bank, and, for an account, questions that are
-- already theirs and so can never reach them in a paid game anyway (ones they wrote or reviewed, and
-- ones they got right in a finished game: get_accepted_questions leaves both out of their paid games).
-- Approved, visible, in their language, with options. p_user NULL (a guest): the practice bank only.
CREATE OR REPLACE FUNCTION public._practice_eligible(p_user uuid, p_topic uuid, p_locale text)
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT qt.questions_id
  FROM questions_table qt
  WHERE qt.topics_id = p_topic
    AND qt.questions_visible
    AND EXISTS (SELECT 1 FROM options_table o WHERE o.questions_id = qt.questions_id)
    AND (SELECT translation FROM translate(qt.questions_identity, p_locale)) IS NOT NULL
    AND (SELECT translation FROM translate(qt.approval_status, p_locale)) = 'Approval.approved'
    AND COALESCE((SELECT value FROM decontrol(qt.language_control, p_locale, p_locale) LIMIT 1), false)
    AND (
      qt.questions_bank = 'practice'
      OR (p_user IS NOT NULL AND (
            (SELECT translation FROM translate(qt.questions_created_by, p_locale)) = p_user::text
         OR (SELECT translation FROM translate(qt.questions_reviewed_by, p_locale)) = p_user::text
         OR EXISTS (
              SELECT 1
              FROM question_tracker_table t
              JOIN pools_question_table pqt ON pqt.pools_question_id = t.pools_question_id
              JOIN pools_table pt ON pt.pools_id = pqt.pools_id
              WHERE pqt.questions_id = qt.questions_id
                AND t.users_id = p_user
                AND t.question_tracker_question_status = 'Question.completed'
                AND pt.pools_completed_at IS NOT NULL)))
    )
$function$;
REVOKE ALL ON FUNCTION public._practice_eligible(uuid, uuid, text) FROM PUBLIC, anon, authenticated;

-- Marks an answer right or wrong, exactly as submit_question_tracker grades a paid one.
CREATE OR REPLACE FUNCTION public._practice_grade(p_question uuid, p_locale text, p_options jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_type text; v_ids uuid[]; v_idents jsonb[]; n int; m int;
BEGIN
  SELECT array_agg(ot.options_id ORDER BY ot.options_id), array_agg(ot.options_identity ORDER BY ot.options_id), qtt.question_type_local_identity
  INTO v_ids, v_idents, v_type
  FROM options_table ot
  JOIN questions_table qt ON qt.questions_id = ot.questions_id
  JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
  WHERE ot.questions_id = p_question AND ot.options_is_correct
  GROUP BY qtt.question_type_local_identity;
  n := CASE WHEN jsonb_typeof(p_options) = 'array' THEN jsonb_array_length(p_options) ELSE 0 END;
  IF v_ids IS NULL OR n = 0 THEN
    RETURN false;
  END IF;
  CASE v_type
    WHEN 'QuestionType.one_choice', 'QuestionType.true_false' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1];
    WHEN 'QuestionType.slider' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1]
         AND ROUND((p_options->0->>'options_identity')::numeric, 3) = ROUND((SELECT translation FROM translate(v_idents[1], p_locale))::numeric, 3);
    WHEN 'QuestionType.fill_gap' THEN
      RETURN n = 1 AND (p_options->0->>'options_id')::uuid = v_ids[1]
         AND LOWER(TRIM(p_options->0->>'options_identity')) = LOWER(TRIM((SELECT translation FROM translate(v_idents[1], p_locale))));
    WHEN 'QuestionType.multiple_choice' THEN
      IF n <> cardinality(v_ids) THEN
        RETURN false;
      END IF;
      SELECT count(*) INTO m FROM unnest(v_ids) c
      WHERE c IN (SELECT (e->>'options_id')::uuid FROM jsonb_array_elements(p_options) e);
      RETURN m = cardinality(v_ids);
    ELSE
      RETURN false;
  END CASE;
EXCEPTION WHEN invalid_text_representation OR numeric_value_out_of_range OR data_exception THEN
  RETURN false;
END;
$function$;
REVOKE ALL ON FUNCTION public._practice_grade(uuid, text, jsonb) FROM PUBLIC, anon, authenticated;

-- A round's figures, from its answers: answered, right, time, and the longest run of right answers.
CREATE OR REPLACE FUNCTION public._practice_recount(p_round uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  UPDATE practice_round_table r
  SET answered = s.answered, correct = s.correct, time_ms = s.time_ms, best_run = s.best_run
  FROM (
    SELECT count(*) FILTER (WHERE a.answered_at IS NOT NULL) AS answered,
           count(*) FILTER (WHERE a.correct) AS correct,
           COALESCE(sum((EXTRACT(EPOCH FROM (a.answered_at - a.served_at)) * 1000)::bigint) FILTER (WHERE a.answered_at IS NOT NULL), 0) AS time_ms,
           COALESCE((SELECT max(c) FROM (
               SELECT count(*) AS c FROM (
                 SELECT x.position - row_number() OVER (ORDER BY x.position) AS grp
                 FROM practice_answer_table x WHERE x.practice_round_id = p_round AND x.correct) y
               GROUP BY y.grp) z), 0) AS best_run
    FROM practice_answer_table a WHERE a.practice_round_id = p_round
  ) s
  WHERE r.practice_round_id = p_round
$function$;
REVOKE ALL ON FUNCTION public._practice_recount(uuid) FROM PUBLIC, anon, authenticated;

-- The question as the quiz screen shows it (the same shape as quiz_next_question's `question`), with
-- its options in this round's own order and nothing that gives the answer away.
CREATE OR REPLACE FUNCTION public._practice_question_json(p_question uuid, p_locale text, p_seed text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object(
    'question_data', jsonb_build_object(
      'questions_id', qt.questions_id,
      'questions_image', qt.questions_image,
      'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale))
    ),
    'options_data', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'options_id', ot.options_id,
        'options_image', ot.options_image,
        'options_identity', preserve_option_identity((SELECT translation FROM translate(ot.options_identity, p_locale)), qtt.question_type_local_identity),
        'options_min', ot.options_min,
        'options_max', ot.options_max,
        'options_unit', ot.options_unit,
        'options_selected', false
      ) ORDER BY md5(p_seed || ot.options_id::text))
      FROM options_table ot WHERE ot.questions_id = qt.questions_id), '[]'::jsonb),
    'question_time_data', jsonb_build_object('question_time_id', qtit.question_time_id, 'question_time_value', qtit.question_time_value),
    'question_type_data', jsonb_build_object(
      'question_type_id', qtt.question_type_id,
      'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity, p_locale)),
      'question_type_local_identity', qtt.question_type_local_identity
    )
  )
  FROM questions_table qt
  LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
  LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
  WHERE qt.questions_id = p_question
$function$;
REVOKE ALL ON FUNCTION public._practice_question_json(uuid, text, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._practice_topic_json(p_topic uuid, p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object('topics_id', t.topics_id, 'topics_identity', (SELECT translation FROM translate(t.topics_identity, p_locale)), 'topics_image', t.topics_image)
  FROM topics_table t WHERE t.topics_id = p_topic
$function$;
REVOKE ALL ON FUNCTION public._practice_topic_json(uuid, text) FROM PUBLIC, anon, authenticated;

-- Start a solo practice round on a topic: up to 10 questions (at least 3), free, nothing to win.
CREATE OR REPLACE FUNCTION public.practice_start(p_locale text, p_topic_id uuid, p_count integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_ids uuid[]; v_n int; v_avail int; v_id uuid; v_today int;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT count(*) INTO v_today FROM practice_round_table WHERE users_id = v_user AND started_at > now() - INTERVAL '1 day';
  IF v_today >= 60 THEN
    RETURN jsonb_build_object('status', 'Practice.limit');
  END IF;
  v_n := LEAST(GREATEST(COALESCE(p_count, 10), 3), 10);
  SELECT count(*) INTO v_avail FROM _practice_eligible(v_user, p_topic_id, p_locale);
  IF v_avail < 3 THEN
    RETURN jsonb_build_object('status', 'Practice.not_enough', 'available', v_avail, 'topic', _practice_topic_json(p_topic_id, p_locale));
  END IF;
  SELECT array_agg(e) INTO v_ids FROM (SELECT e FROM _practice_eligible(v_user, p_topic_id, p_locale) e ORDER BY random() LIMIT v_n) s;
  INSERT INTO practice_round_table (users_id, topics_id, questions, locale)
  VALUES (v_user, p_topic_id, v_ids, COALESCE(p_locale, 'en'))
  RETURNING practice_round_id INTO v_id;
  RETURN jsonb_build_object('status', 'Practice.ready', 'practice_round_id', v_id, 'total', cardinality(v_ids),
                            'topic', _practice_topic_json(p_topic_id, p_locale));
END;
$function$;

-- The next question of a round (a question served and not answered comes back; one left past its time
-- is a miss, so the round moves on). Options come with it: practice has no reading delay.
CREATE OR REPLACE FUNCTION public.practice_next(p_locale text, p_round_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_round practice_round_table; v_row practice_answer_table; v_pos int; v_total int; v_limit numeric;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id AND users_id = v_user FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Practice.not_found');
  END IF;
  v_total := cardinality(v_round.questions);

  UPDATE practice_answer_table pa
  SET answered_at = pa.served_at + make_interval(secs => COALESCE(qtit.question_time_value, 0)), correct = false
  FROM questions_table qt
  LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
  WHERE pa.practice_round_id = p_round_id AND pa.answered_at IS NULL AND qt.questions_id = pa.questions_id
    AND clock_timestamp() > pa.served_at + make_interval(secs => COALESCE(qtit.question_time_value, 0) + 3);
  PERFORM _practice_recount(p_round_id);
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id;

  IF v_round.finished_at IS NULL THEN
    SELECT * INTO v_row FROM practice_answer_table WHERE practice_round_id = p_round_id AND answered_at IS NULL ORDER BY position LIMIT 1;
    IF NOT FOUND THEN
      SELECT COALESCE(max(position), 0) + 1 INTO v_pos FROM practice_answer_table WHERE practice_round_id = p_round_id;
      IF v_pos <= v_total THEN
        INSERT INTO practice_answer_table (practice_round_id, position, questions_id)
        VALUES (p_round_id, v_pos, v_round.questions[v_pos])
        RETURNING * INTO v_row;
      END IF;
    END IF;
  END IF;

  IF v_row.position IS NULL THEN
    RETURN jsonb_build_object('status', 'Practice.done', 'answered', v_round.answered, 'correct', v_round.correct, 'total', v_total);
  END IF;
  SELECT qtit.question_time_value INTO v_limit
  FROM questions_table qt LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
  WHERE qt.questions_id = v_row.questions_id;
  RETURN jsonb_build_object(
    'status', 'Question.served',
    'position', v_row.position,
    'total', v_total,
    'answered', v_round.answered,
    'correct', v_round.correct,
    'time_left_ms', GREATEST(0, (COALESCE(v_limit, 0) * 1000)::int - (EXTRACT(EPOCH FROM (clock_timestamp() - v_row.served_at)) * 1000)::int),
    'question', _practice_question_json(v_row.questions_id, p_locale, p_round_id::text));
END;
$function$;

-- Answer the question at a position: right or wrong straight away, with the right answer to learn
-- from. Timed by the server; more than 3 s past the limit is a miss.
CREATE OR REPLACE FUNCTION public.practice_answer(p_locale text, p_round_id uuid, p_position integer, p_options jsonb, p_signals jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_round practice_round_table; v_row practice_answer_table; v_limit numeric; v_type text;
        v_late boolean; v_ok boolean; v_at timestamptz;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id AND users_id = v_user FOR UPDATE;
  IF NOT FOUND OR v_round.finished_at IS NOT NULL THEN
    RETURN jsonb_build_object('status', 'Practice.not_found');
  END IF;
  SELECT * INTO v_row FROM practice_answer_table WHERE practice_round_id = p_round_id AND position = p_position FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Practice.not_served');
  END IF;
  IF v_row.answered_at IS NOT NULL THEN
    RETURN jsonb_build_object('status', 'Practice.already', 'correct', v_row.correct);
  END IF;
  SELECT qtit.question_time_value, qtt.question_type_local_identity INTO v_limit, v_type
  FROM questions_table qt
  LEFT JOIN question_time_table qtit ON qtit.question_time_id = qt.question_time_id
  LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
  WHERE qt.questions_id = v_row.questions_id;
  v_at := clock_timestamp();
  v_late := v_at > v_row.served_at + make_interval(secs => COALESCE(v_limit, 0) + 3);
  v_ok := NOT v_late AND _practice_grade(v_row.questions_id, p_locale, p_options);
  UPDATE practice_answer_table
  SET answered_at = LEAST(v_at, v_row.served_at + make_interval(secs => COALESCE(v_limit, 0))),
      correct = v_ok, chosen = p_options, signals = p_signals
  WHERE practice_round_id = p_round_id AND position = p_position;
  PERFORM _practice_recount(p_round_id);
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id;
  RETURN jsonb_build_object(
    'status', 'Practice.answered',
    'correct', v_ok,
    'late', v_late,
    'time_ms', LEAST((EXTRACT(EPOCH FROM (v_at - v_row.served_at)) * 1000)::bigint, (COALESCE(v_limit, 0) * 1000)::bigint),
    'correct_options', COALESCE((SELECT jsonb_agg(ot.options_id) FROM options_table ot WHERE ot.questions_id = v_row.questions_id AND ot.options_is_correct), '[]'::jsonb),
    'correct_text', CASE WHEN v_type IN ('QuestionType.slider', 'QuestionType.fill_gap') THEN
        (SELECT (SELECT translation FROM translate(ot.options_identity, p_locale)) FROM options_table ot
         WHERE ot.questions_id = v_row.questions_id AND ot.options_is_correct LIMIT 1) END,
    'answered', v_round.answered,
    'correct_count', v_round.correct,
    'total', cardinality(v_round.questions));
END;
$function$;

-- Finish a round: the score, and the daily streak kept alive (owner: practice counts toward streaks
-- only; no missions, achievements, points or prizes).
CREATE OR REPLACE FUNCTION public.practice_finish(p_locale text, p_round_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_round practice_round_table; v_streak jsonb;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id AND users_id = v_user FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Practice.not_found');
  END IF;
  PERFORM _practice_recount(p_round_id);
  IF v_round.finished_at IS NULL THEN
    UPDATE practice_round_table SET finished_at = now() WHERE practice_round_id = p_round_id;
  END IF;
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id;
  IF v_round.answered > 0 THEN
    v_streak := claim_user_streaks(p_locale);
  END IF;
  RETURN jsonb_build_object(
    'status', 'Practice.finished',
    'practice_round_id', p_round_id,
    'topic', _practice_topic_json(v_round.topics_id, p_locale),
    'total', cardinality(v_round.questions),
    'answered', v_round.answered,
    'correct', v_round.correct,
    'accuracy', CASE WHEN v_round.answered > 0 THEN ROUND(v_round.correct * 100.0 / v_round.answered) ELSE 0 END,
    'average_ms', CASE WHEN v_round.answered > 0 THEN v_round.time_ms / v_round.answered ELSE 0 END,
    'best_run', v_round.best_run,
    'streak_status', v_streak->>'status',
    'daily_streaks_details', v_streak->'daily_streaks_details');
END;
$function$;

-- How you are doing in practice: rounds, accuracy, speed, best run, this week, and your strongest topics.
CREATE OR REPLACE FUNCTION public.practice_stats(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v record;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT count(*) AS rounds, COALESCE(sum(answered), 0) AS answered, COALESCE(sum(correct), 0) AS correct,
         COALESCE(sum(time_ms), 0) AS time_ms, COALESCE(max(best_run), 0) AS best_run, max(started_at) AS last_at,
         count(*) FILTER (WHERE started_at > now() - INTERVAL '7 days') AS week
  INTO v
  FROM practice_round_table WHERE users_id = v_user AND answered > 0;
  RETURN jsonb_build_object(
    'status', 'PracticeStats.success',
    'rounds', v.rounds,
    'answered', v.answered,
    'correct', v.correct,
    'accuracy', CASE WHEN v.answered > 0 THEN ROUND(v.correct * 100.0 / v.answered) ELSE 0 END,
    'average_ms', CASE WHEN v.answered > 0 THEN v.time_ms / v.answered ELSE 0 END,
    'best_run', v.best_run,
    'rounds_this_week', v.week,
    'last_round_at', v.last_at,
    'strongest', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('topic', _practice_topic_json(s.topics_id, p_locale), 'answered', s.a, 'accuracy', ROUND(s.c * 100.0 / s.a)) ORDER BY s.c::numeric / s.a DESC, s.a DESC)
      FROM (SELECT topics_id, sum(answered) AS a, sum(correct) AS c FROM practice_round_table
            WHERE users_id = v_user AND answered > 0 GROUP BY topics_id HAVING sum(answered) >= 5
            ORDER BY sum(correct)::numeric / sum(answered) DESC, sum(answered) DESC LIMIT 3) s), '[]'::jsonb));
END;
$function$;

-- ── Public practice (no account; nothing stored) ──────────────────────────────────────────────────
-- Only question types the device can mark (one choice, true or false, multiple choice).
CREATE OR REPLACE FUNCTION public.practice_public_topics(p_locale text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object('status', 'Practice.topics', 'topics', COALESCE(jsonb_agg(x.j ORDER BY x.n DESC), '[]'::jsonb))
  FROM (
    SELECT _practice_topic_json(t.topics_id, p_locale) || jsonb_build_object('questions', count(*)) AS j, count(*) AS n
    FROM topics_table t
    CROSS JOIN LATERAL _practice_eligible(NULL, t.topics_id, p_locale) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE t.topics_visible
      AND qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice')
    GROUP BY t.topics_id
    HAVING count(*) >= 3
    ORDER BY count(*) DESC
    LIMIT 30
  ) x
$function$;

-- A round for someone without an account: the questions with their answers marked, so the device
-- can mark each one; nothing is written. Practice-bank questions only (never a paid one).
CREATE OR REPLACE FUNCTION public.practice_public_round(p_locale text, p_topic_id uuid, p_count integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_ids uuid[]; v_n int := LEAST(GREATEST(COALESCE(p_count, 10), 3), 10);
BEGIN
  SELECT array_agg(s.id) INTO v_ids FROM (
    SELECT e AS id
    FROM _practice_eligible(NULL, p_topic_id, p_locale) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice')
    ORDER BY random() LIMIT v_n) s;
  IF COALESCE(cardinality(v_ids), 0) < 3 THEN
    RETURN jsonb_build_object('status', 'Practice.not_enough', 'available', COALESCE(cardinality(v_ids), 0), 'topic', _practice_topic_json(p_topic_id, p_locale));
  END IF;
  RETURN jsonb_build_object(
    'status', 'Practice.ready',
    'total', cardinality(v_ids),
    'topic', _practice_topic_json(p_topic_id, p_locale),
    'questions', (
      SELECT jsonb_agg(
        _practice_question_json(q.id, p_locale, q.id::text)
        || jsonb_build_object('correct_options', COALESCE((SELECT jsonb_agg(ot.options_id) FROM options_table ot WHERE ot.questions_id = q.id AND ot.options_is_correct), '[]'::jsonb))
        ORDER BY q.ord)
      FROM unnest(v_ids) WITH ORDINALITY AS q(id, ord)));
END;
$function$;

-- A contributor marks one of their own questions practice-only (no earnings; it never goes into a
-- paid game, one way). Service callers (Academix staff tools) may mark any question.
CREATE OR REPLACE FUNCTION public.practice_mark_question(p_locale text, p_question_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_service boolean := coalesce(auth.jwt()->>'role', '') = 'service_role' OR session_user IN ('service_role', 'postgres');
        v_q questions_table;
BEGIN
  IF NOT v_service AND (v_user IS NULL OR public.is_guest()) THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT * INTO v_q FROM questions_table WHERE questions_id = p_question_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Practice.not_found');
  END IF;
  IF NOT v_service AND (SELECT translation FROM translate(v_q.questions_created_by, p_locale)) IS DISTINCT FROM v_user::text THEN
    RETURN jsonb_build_object('status', 'Practice.not_yours');
  END IF;
  IF v_q.questions_bank = 'practice' THEN
    RETURN jsonb_build_object('status', 'Practice.marked');
  END IF;
  UPDATE questions_table SET questions_bank = 'practice' WHERE questions_id = p_question_id;
  RETURN jsonb_build_object('status', 'Practice.marked');
END;
$function$;

REVOKE ALL ON FUNCTION public.practice_start(text, uuid, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.practice_next(text, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.practice_answer(text, uuid, integer, jsonb, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.practice_finish(text, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.practice_stats(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.practice_mark_question(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.practice_start(text, uuid, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.practice_next(text, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.practice_answer(text, uuid, integer, jsonb, jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.practice_finish(text, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.practice_stats(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.practice_mark_question(text, uuid) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.practice_public_topics(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.practice_public_round(text, uuid, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.practice_public_topics(text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.practice_public_round(text, uuid, integer) TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_accepted_questions(p_user_id uuid, p_topic_id uuid, p_locale text, p_country text, p_age text, p_gender text, p_status text DEFAULT 'Approval.approved'::text, p_visible boolean DEFAULT true, p_tracker_status text DEFAULT 'Question.completed'::text)
 RETURNS SETOF questions_table
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    RETURN QUERY
    SELECT qt.*
    FROM questions_table qt
 
    -- Materialize all translate()/decontrol() calls once per row
    -- using LATERAL. Each fires exactly once regardless of how many
    -- conditions reference the result.
    CROSS JOIN LATERAL (
        SELECT translation AS identity_translation
        FROM translate(qt.questions_identity, p_locale)
    ) tr_identity
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS creator_id
        FROM translate(qt.questions_created_by, p_locale)
    ) tr_creator
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS reviewer_id
        FROM translate(qt.questions_reviewed_by, p_locale)
    ) tr_reviewer
    CROSS JOIN LATERAL (
        SELECT translation AS status_translation
        FROM translate(qt.approval_status, p_locale)
    ) tr_status
    CROSS JOIN LATERAL (
        SELECT value AS lang_ok
        FROM decontrol(qt.language_control, p_locale, p_locale)
    ) dc_lang
    CROSS JOIN LATERAL (
        SELECT value AS country_ok
        FROM decontrol(qt.country_control, p_country, p_locale)
    ) dc_country
    CROSS JOIN LATERAL (
        SELECT value AS gender_ok
        FROM decontrol(qt.gender_control, p_gender, p_locale)
    ) dc_gender
    CROSS JOIN LATERAL (
        SELECT value AS age_ok
        FROM decontrol(qt.age_control, p_age, p_locale)
    ) dc_age
 
    WHERE
        -- Index-friendly filter first — eliminates most rows before
        -- the lateral joins even execute for those rows.
        qt.topics_id       = p_topic_id
        AND qt.questions_visible = p_visible
        -- _quiz_04p: a practice question never goes into a paid game.
        AND qt.questions_bank = 'paid'
 
        -- Now filter on the pre-materialized values
        AND tr_identity.identity_translation IS NOT NULL
        AND tr_creator.creator_id  <> p_user_id
        AND tr_reviewer.reviewer_id <> p_user_id
        AND dc_lang.lang_ok       = true
        AND dc_country.country_ok = true
        AND dc_gender.gender_ok   = true
        AND dc_age.age_ok         = true
        AND tr_status.status_translation = p_status
 
        -- Tracker exclusion: user has not already completed this question
        AND NOT EXISTS (
            SELECT 1
            FROM question_tracker_table qtt
            JOIN pools_question_table pqt
                ON pqt.pools_question_id = qtt.pools_question_id
            WHERE pqt.questions_id                          = qt.questions_id
              AND qtt.users_id                              = p_user_id
              AND qtt.question_tracker_question_status      = p_tracker_status
        );
END;
$function$;

DO $test$
DECLARE v_user uuid; v_topic uuid; v_country text; v_gender text; v_age text; r jsonb; n jsonb; a jsonb; f jsonb; s jsonb; p jsonb; t jsonb;
        v_round uuid; v_pos int; v_q uuid; v_opts jsonb; v_paid_before int; v_paid_after int; v_back text := 'no error';
BEGIN
  -- Someone who got questions right in a finished game, on that topic.
  SELECT t2.users_id, qt.topics_id INTO v_user, v_topic
  FROM question_tracker_table t2
  JOIN pools_question_table pqt ON pqt.pools_question_id = t2.pools_question_id
  JOIN pools_table pt ON pt.pools_id = pqt.pools_id AND pt.pools_completed_at IS NOT NULL
  JOIN questions_table qt ON qt.questions_id = pqt.questions_id
  WHERE t2.question_tracker_question_status = 'Question.completed'
  GROUP BY t2.users_id, qt.topics_id ORDER BY count(*) DESC LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
  SELECT g.country, g.gender, g.age INTO v_country, v_gender, v_age FROM gate_check(NULL, 'en') g;

  -- Paid selection leaves practice questions out, and practice never goes back to paid.
  SELECT count(*) INTO v_paid_before FROM questions_table WHERE topics_id = v_topic AND questions_bank = 'paid';
  UPDATE questions_table SET questions_bank = 'practice' WHERE topics_id = v_topic;
  SELECT count(*) INTO v_paid_after FROM get_accepted_questions(v_user, v_topic, 'en', v_country, v_age, v_gender);
  IF v_paid_after <> 0 THEN RAISE EXCEPTION 'TEST: a practice question is still offered for paid games (%)', v_paid_after; END IF;
  BEGIN
    UPDATE questions_table SET questions_bank = 'paid' WHERE topics_id = v_topic;
  EXCEPTION WHEN insufficient_privilege THEN v_back := 'refused';
  END;
  IF v_back <> 'refused' THEN RAISE EXCEPTION 'TEST: practice went back to paid'; END IF;

  -- A round: first answer right, second wrong, then finish.
  r := practice_start('en', v_topic, 5);
  IF r->>'status' <> 'Practice.ready' THEN RAISE EXCEPTION 'TEST: start %', r; END IF;
  v_round := (r->>'practice_round_id')::uuid;
  n := practice_next('en', v_round);
  IF n->>'status' <> 'Question.served' OR jsonb_array_length(n->'question'->'options_data') = 0 THEN RAISE EXCEPTION 'TEST: next %', n; END IF;
  IF (n->'question'->'options_data'->0) ? 'options_is_correct' THEN RAISE EXCEPTION 'TEST: the answer leaked'; END IF;
  v_pos := (n->>'position')::int; v_q := (n->'question'->'question_data'->>'questions_id')::uuid;
  SELECT jsonb_agg(jsonb_build_object('options_id', ot.options_id, 'options_identity', (SELECT translation FROM translate(ot.options_identity, 'en'))))
  INTO v_opts FROM options_table ot WHERE ot.questions_id = v_q AND ot.options_is_correct;
  a := practice_answer('en', v_round, v_pos, v_opts, '{"left_app": 0}'::jsonb);
  IF (a->>'correct')::boolean IS NOT TRUE THEN RAISE EXCEPTION 'TEST: a right answer marked wrong %', a; END IF;
  IF practice_answer('en', v_round, v_pos, v_opts)->>'status' <> 'Practice.already' THEN RAISE EXCEPTION 'TEST: answered twice'; END IF;
  n := practice_next('en', v_round);
  IF (n->>'position')::int <> v_pos + 1 THEN RAISE EXCEPTION 'TEST: did not move on %', n; END IF;
  a := practice_answer('en', v_round, (n->>'position')::int, '[]'::jsonb);
  IF (a->>'correct')::boolean IS NOT FALSE OR jsonb_array_length(a->'correct_options') = 0 THEN RAISE EXCEPTION 'TEST: wrong answer %', a; END IF;
  f := practice_finish('en', v_round);
  IF f->>'status' <> 'Practice.finished' OR (f->>'answered')::int <> 2 OR (f->>'correct')::int <> 1 OR (f->>'best_run')::int <> 1 THEN RAISE EXCEPTION 'TEST: finish %', f; END IF;
  IF f->>'streak_status' NOT IN ('StreaksReward.success', 'StreaksReward.existing') THEN RAISE EXCEPTION 'TEST: streak %', f; END IF;
  s := practice_stats('en');
  IF (s->>'rounds')::int < 1 OR (s->>'answered')::int < 2 THEN RAISE EXCEPTION 'TEST: stats %', s; END IF;

  -- Without an account: the bank's questions with their answers marked; nothing written.
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  IF practice_start('en', v_topic)->>'status' <> 'Practice.sign_in' THEN RAISE EXCEPTION 'TEST: anon started a stored round'; END IF;
  p := practice_public_round('en', v_topic, 10);
  t := practice_public_topics('en');
  RAISE EXCEPTION 'DRYRUN_OK paid_on_topic_before=% paid_after=% round=% next_pos=% finish=% streak=% stats_rounds=% public=% public_q=% public_topics=%',
    v_paid_before, v_paid_after, r->>'total', n->>'position', f->>'accuracy', f->>'streak_status', s->>'rounds',
    p->>'status', COALESCE(jsonb_array_length(p->'questions'), 0), jsonb_array_length(t->'topics');
END
$test$;
ROLLBACK;
