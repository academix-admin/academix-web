-- _trust_02 TEST (dry run): rolled back.
BEGIN;
ALTER TABLE public.questions_table
  ADD COLUMN IF NOT EXISTS questions_suspended_at timestamptz,
  ADD COLUMN IF NOT EXISTS questions_pulled_at timestamptz;
COMMENT ON COLUMN public.questions_table.questions_suspended_at IS '_trust_02: paused in paid games by player reports until an administrator decides';
COMMENT ON COLUMN public.questions_table.questions_pulled_at IS '_trust_02: an upheld report found the answer wrong; out of paid games and practice for good';

CREATE TABLE IF NOT EXISTS public.answer_report_table (
  answer_report_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  questions_id uuid NOT NULL REFERENCES public.questions_table(questions_id),
  users_id uuid NOT NULL,
  pools_id uuid,
  reason text NOT NULL CHECK (reason IN ('Report.wrong_answer', 'Report.two_answers', 'Report.out_of_date', 'Report.unclear', 'Report.other')),
  note text CHECK (note IS NULL OR length(note) <= 300),
  locale text,
  report_status text NOT NULL DEFAULT 'open' CHECK (report_status IN ('open', 'upheld', 'dismissed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  decided_at timestamptz,
  decided_by uuid,
  reward_code_id uuid,
  UNIQUE (questions_id, users_id)
);
CREATE INDEX IF NOT EXISTS answer_report_open_idx ON public.answer_report_table (questions_id, created_at) WHERE report_status = 'open';
CREATE INDEX IF NOT EXISTS answer_report_user_idx ON public.answer_report_table (users_id, created_at);

CREATE TABLE IF NOT EXISTS public.question_correction_table (
  correction_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  questions_id uuid NOT NULL UNIQUE REFERENCES public.questions_table(questions_id),
  decided_by uuid NOT NULL,
  note text,
  creator_id uuid,
  reviewer_id uuid,
  pools_checked int NOT NULL DEFAULT 0,
  members_paid int NOT NULL DEFAULT 0,
  total_paid numeric NOT NULL DEFAULT 0,
  credits_given int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.question_correction_pay_table (
  correction_pay_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  correction_id uuid NOT NULL REFERENCES public.question_correction_table(correction_id),
  pools_id uuid NOT NULL,
  users_id uuid NOT NULL,
  old_rank int, new_rank int,
  old_price numeric, new_price numeric,
  amount numeric NOT NULL,
  pay_status text NOT NULL CHECK (pay_status IN ('paid', 'skipped_hold', 'failed')),
  transaction_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (correction_id, pools_id, users_id)
);

-- Only the functions below read or write these (security definer); nobody reads them directly.
ALTER TABLE public.answer_report_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.question_correction_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.question_correction_pay_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.answer_report_table, public.question_correction_table, public.question_correction_pay_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._correction_ranks(p_pool uuid, p_question uuid)
 RETURNS TABLE(users_id uuid, old_rank int, new_rank int, old_price numeric, new_price numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _trust_02: the game ranked again without one question, by rank_pool_quiz's own order (right
  -- answers, then answered anything, then the server's time, then who joined first). A prize belongs to
  -- a rank, so the new prize is what the member who held that rank was given.
  WITH bad AS (
    SELECT pools_question_id FROM pools_question_table WHERE pools_id = p_pool AND questions_id = p_question
  ), m AS (
    SELECT pmt.users_id, pmt.pools_members_rank AS old_rank, COALESCE(pmt.pools_members_price, 0) AS old_price,
           pmt.pools_completed_question_tracker_size - (
             SELECT count(*) FROM question_tracker_table t
             WHERE t.users_id = pmt.users_id AND t.pools_question_id IN (SELECT pools_question_id FROM bad)
               AND t.question_tracker_question_status = 'Question.completed') AS size_new,
           NOT EXISTS (
             SELECT 1 FROM question_tracker_table qtt
             JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
             WHERE pqt.pools_id = p_pool AND qtt.users_id = pmt.users_id) AS no_show,
           pmt.pools_completed_question_tracker_time AS tm, pmt.sort_created_id AS joined
    FROM pools_members_table pmt WHERE pmt.pools_id = p_pool
  ), r AS (
    SELECT m.*, (ROW_NUMBER() OVER (ORDER BY size_new DESC, no_show ASC, tm ASC, joined ASC))::int AS new_rank FROM m
  )
  SELECT r.users_id, r.old_rank, r.new_rank, r.old_price, COALESCE(p.pools_members_price, 0)
  FROM r LEFT JOIN pools_members_table p ON p.pools_id = p_pool AND p.pools_members_rank = r.new_rank
$function$;

CREATE OR REPLACE FUNCTION public._correction_pools(p_question uuid)
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _trust_02: settled paid games that used the question.
  SELECT DISTINCT pt.pools_id
  FROM pools_question_table pqt JOIN pools_table pt ON pt.pools_id = pqt.pools_id
  WHERE pqt.questions_id = p_question
    AND pt.pools_rewarded_at IS NOT NULL
    AND COALESCE(pt.pools_total_amount, 0) > 0
$function$;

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
        -- _trust_02: not while paused by reports, never once pulled.
        AND qt.questions_suspended_at IS NULL
        AND qt.questions_pulled_at IS NULL
 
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
    AND qt.questions_pulled_at IS NULL  -- _trust_02: a wrong answer leaves practice too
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

CREATE OR REPLACE FUNCTION public.quiz_review(p_locale text, p_pool_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_01 (5.4e rule 1): after a game is over, each member sees its questions in the order they
-- were asked, what they answered, the right answer, and the question's explanation and source.
-- Members only, and only once the pool is completed (nobody can read answers while play is open).
DECLARE v_user uuid := auth.uid(); v_pool pools_table;
BEGIN
  IF v_user IS NULL THEN
    RETURN jsonb_build_object('status', 'Review.not_allowed');
  END IF;
  SELECT * INTO v_pool FROM pools_table WHERE pools_id = p_pool_id;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = p_pool_id AND m.users_id = v_user) THEN
    RETURN jsonb_build_object('status', 'Review.not_allowed');
  END IF;
  IF v_pool.pools_completed_at IS NULL OR btrim(v_pool.pools_completed_at) = '' THEN
    RETURN jsonb_build_object('status', 'Review.not_ready');
  END IF;
  RETURN jsonb_build_object(
    'status', 'Review.ready',
    -- _trust_02: what Academix paid you when a wrong answer in this game was taken out
    'corrections', COALESCE((SELECT jsonb_agg(jsonb_build_object('amount', cp.amount, 'old_rank', cp.old_rank, 'new_rank', cp.new_rank, 'at', cp.created_at))
                             FROM question_correction_pay_table cp WHERE cp.pools_id = p_pool_id AND cp.users_id = v_user AND cp.pay_status = 'paid'), '[]'::jsonb),
    'questions', COALESCE((
      SELECT jsonb_agg(x.item ORDER BY x.served_first, x.served_at, x.ord)
      FROM (
        SELECT (s.served_at IS NULL) AS served_first, s.served_at,
               md5(p_pool_id::text || v_user::text || pqt.pools_question_id::text) AS ord,
               jsonb_build_object(
                 'pools_question_id', pqt.pools_question_id,
                 'questions_id', qt.questions_id,
                 'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale)),
                 'questions_image', qt.questions_image,
                 'question_type_local_identity', qtt.question_type_local_identity,
                 'your_status', tr.question_tracker_question_status,
                 'your_text', (SELECT ott.option_tracker_identity FROM option_tracker_table ott
                               WHERE ott.question_tracker_id = tr.question_tracker_id AND ott.option_tracker_identity IS NOT NULL LIMIT 1),
                 'options', COALESCE((
                    SELECT jsonb_agg(jsonb_build_object(
                      'options_id', ot.options_id,
                      'options_identity', preserve_option_identity((SELECT translation FROM translate(ot.options_identity, p_locale)), qtt.question_type_local_identity),
                      'options_image', ot.options_image,
                      'options_min', ot.options_min,
                      'options_max', ot.options_max,
                      'options_unit', ot.options_unit,
                      'correct', ot.options_is_correct,
                      'chosen', EXISTS (SELECT 1 FROM option_tracker_table ott
                                        WHERE ott.question_tracker_id = tr.question_tracker_id AND ott.options_id = ot.options_id)
                    ) ORDER BY md5(p_pool_id::text || v_user::text || ot.options_id::text))
                    FROM options_table ot WHERE ot.questions_id = qt.questions_id), '[]'::jsonb),
                 'explanation', _question_explanation(qt.questions_id, p_locale),
                 -- _trust_02: you reported it; it was found wrong and taken out
                 'reported', EXISTS (SELECT 1 FROM answer_report_table ar WHERE ar.questions_id = qt.questions_id AND ar.users_id = v_user),
                 'pulled', qt.questions_pulled_at IS NOT NULL,
                 'source', NULLIF(btrim(COALESCE(qt.questions_source, '')), '')
               ) AS item
        FROM pools_question_table pqt
        JOIN questions_table qt ON qt.questions_id = pqt.questions_id
        LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
        LEFT JOIN pools_question_serve_table s ON s.pools_question_id = pqt.pools_question_id AND s.users_id = v_user
        LEFT JOIN question_tracker_table tr ON tr.pools_question_id = pqt.pools_question_id AND tr.users_id = v_user
        WHERE pqt.pools_id = p_pool_id
      ) x), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.report_answer(p_locale text, p_questions_id uuid, p_pool_id uuid, p_reason text, p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_02 (5.4e rule 4): "Report this answer". Only someone who answered the question can report it:
-- a member of a finished game it was in (p_pool_id), or in their own practice (p_pool_id null). One
-- report per person per question, 10 a day. Reports from 3 different players in 7 days pause the
-- question in paid games until an administrator decides.
DECLARE v_user uuid := auth.uid(); v_id uuid; v_recent int; v_paused boolean := false;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Report.sign_in');
  END IF;
  IF p_reason NOT IN ('Report.wrong_answer', 'Report.two_answers', 'Report.out_of_date', 'Report.unclear', 'Report.other') THEN
    RETURN jsonb_build_object('status', 'Report.bad_reason');
  END IF;
  IF p_reason = 'Report.other' AND length(btrim(COALESCE(p_note, ''))) < 5 THEN
    RETURN jsonb_build_object('status', 'Report.need_note');
  END IF;
  IF p_pool_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM pools_table pt
      JOIN pools_members_table m ON m.pools_id = pt.pools_id AND m.users_id = v_user
      JOIN pools_question_table pqt ON pqt.pools_id = pt.pools_id AND pqt.questions_id = p_questions_id
      WHERE pt.pools_id = p_pool_id AND pt.pools_completed_at IS NOT NULL AND btrim(pt.pools_completed_at) <> ''
    ) THEN
      RETURN jsonb_build_object('status', 'Report.not_allowed');
    END IF;
  ELSIF NOT EXISTS (
    SELECT 1 FROM practice_answer_table pa JOIN practice_round_table pr ON pr.practice_round_id = pa.practice_round_id
    WHERE pa.questions_id = p_questions_id AND pr.users_id = v_user AND pa.answered_at IS NOT NULL
  ) THEN
    RETURN jsonb_build_object('status', 'Report.not_allowed');
  END IF;
  IF (SELECT count(*) FROM answer_report_table WHERE users_id = v_user AND created_at > now() - interval '1 day') >= 10 THEN
    RETURN jsonb_build_object('status', 'Report.too_many');
  END IF;

  INSERT INTO answer_report_table (questions_id, users_id, pools_id, reason, note, locale)
  VALUES (p_questions_id, v_user, p_pool_id, p_reason, NULLIF(left(btrim(COALESCE(p_note, '')), 300), ''), p_locale)
  ON CONFLICT (questions_id, users_id) DO NOTHING
  RETURNING answer_report_id INTO v_id;
  IF v_id IS NULL THEN
    RETURN jsonb_build_object('status', 'Report.already');
  END IF;

  SELECT count(DISTINCT users_id) INTO v_recent FROM answer_report_table
  WHERE questions_id = p_questions_id AND report_status = 'open' AND created_at > now() - interval '7 days';
  IF v_recent >= 3 THEN
    UPDATE questions_table SET questions_suspended_at = now()
    WHERE questions_id = p_questions_id AND questions_suspended_at IS NULL AND questions_pulled_at IS NULL;
    v_paused := FOUND;
  END IF;
  RETURN jsonb_build_object('status', 'Report.sent', 'paused', v_paused);
END;
$function$;

CREATE OR REPLACE FUNCTION public.answer_reports(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_02: open reports for administrators, one entry per question: the question, its answers with
-- the marked one, its explanation and source, every report, and how many settled paid games used it.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF NOT public._is_examiner(v_user) THEN
    RETURN jsonb_build_object('status', 'Report.not_allowed');
  END IF;
  RETURN jsonb_build_object('status', 'Report.list', 'questions', COALESCE((
    SELECT jsonb_agg(x.item ORDER BY x.n DESC, x.first_at)
    FROM (
      SELECT count(*) AS n, min(ar.created_at) AS first_at, jsonb_build_object(
        'questions_id', qt.questions_id,
        'questions_text', (SELECT translation FROM translate(qt.questions_identity, p_locale)),
        'question_type_local_identity', qtt.question_type_local_identity,
        'topic', (SELECT translation FROM translate(tt.topics_identity, p_locale)),
        'suspended', qt.questions_suspended_at IS NOT NULL,
        'explanation', _question_explanation(qt.questions_id, p_locale),
        'source', NULLIF(btrim(COALESCE(qt.questions_source, '')), ''),
        'writer', get_user_fields((SELECT translation FROM translate(qt.questions_created_by, p_locale))::uuid, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
        'options', COALESCE((SELECT jsonb_agg(jsonb_build_object(
            'options_id', ot.options_id,
            'options_identity', preserve_option_identity((SELECT translation FROM translate(ot.options_identity, p_locale)), qtt.question_type_local_identity),
            'correct', ot.options_is_correct) ORDER BY ot.options_created_at)
          FROM options_table ot WHERE ot.questions_id = qt.questions_id), '[]'::jsonb),
        'paid_games', (SELECT count(*) FROM _correction_pools(qt.questions_id)),
        'reports', jsonb_agg(jsonb_build_object(
            'reason', ar.reason, 'note', ar.note, 'at', ar.created_at, 'in_game', ar.pools_id IS NOT NULL,
            'by', get_user_fields(ar.users_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])) ORDER BY ar.created_at)
      ) AS item
      FROM answer_report_table ar
      JOIN questions_table qt ON qt.questions_id = ar.questions_id
      LEFT JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
      LEFT JOIN topics_table tt ON tt.topics_id = qt.topics_id
      WHERE ar.report_status = 'open'
      GROUP BY qt.questions_id, qtt.question_type_local_identity, tt.topics_identity
    ) x), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.answer_report_preview(p_locale text, p_questions_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_02: before upholding, what it costs: each settled paid game re-ranked without the question,
-- and what Academix would pay. A member whose prize is held or voided by a prize check is not paid.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF NOT public._is_examiner(v_user) THEN
    RETURN jsonb_build_object('status', 'Report.not_allowed');
  END IF;
  RETURN (
    WITH rows AS (
      SELECT p.pools_id, r.*, GREATEST(r.new_price - r.old_price, 0) AS diff,
             EXISTS (SELECT 1 FROM prize_hold_table h WHERE h.pools_id = p.pools_id AND h.users_id = r.users_id AND h.hold_status IN ('held', 'voided')) AS held
      FROM _correction_pools(p_questions_id) p(pools_id), LATERAL _correction_ranks(p.pools_id, p_questions_id) r
    )
    SELECT jsonb_build_object(
      'status', 'Report.preview',
      'games', (SELECT count(DISTINCT pools_id) FROM rows),
      'players', (SELECT count(*) FROM rows WHERE diff > 0 AND NOT held),
      'total', COALESCE((SELECT sum(diff) FROM rows WHERE diff > 0 AND NOT held), 0),
      'held', (SELECT count(*) FROM rows WHERE diff > 0 AND held),
      'reporters', (SELECT count(*) FROM answer_report_table WHERE questions_id = p_questions_id AND report_status = 'open'),
      'credit', 100,
      'payouts', COALESCE((SELECT jsonb_agg(jsonb_build_object(
          'pools_id', pools_id, 'old_rank', old_rank, 'new_rank', new_rank, 'amount', diff, 'held', held,
          'player', get_user_fields(users_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])) ORDER BY diff DESC)
        FROM rows WHERE diff > 0), '[]'::jsonb)));
END;
$function$;

CREATE OR REPLACE FUNCTION public.answer_report_decide(p_locale text, p_questions_id uuid, p_decision text, p_note text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_02 (owner, 23 Dec 2026). Administrators only, never on a question they wrote or reviewed, or
-- one used in a paid game they played. Dismiss: reports closed, a pause by reports lifted. Uphold: the
-- question is pulled (paid games and practice, for good); every player who reported it before now
-- gets a 100-coin play credit for 7 days; every settled paid game that used it is re-ranked without
-- it and anyone whose prize would have been higher is paid the difference by Academix (the same path
-- as a released prize); nobody gives anything back. Done once per question.
DECLARE
  v_user uuid := auth.uid(); v_q questions_table; v_cid uuid; v_creator uuid; v_reviewer uuid;
  rec record; rp jsonb; sp jsonb; tx jsonb; tid uuid; v_code jsonb;
  v_games int := 0; v_paid int := 0; v_total numeric := 0; v_credits int := 0;
BEGIN
  IF NOT public._is_examiner(v_user) THEN
    RETURN jsonb_build_object('status', 'Report.not_allowed');
  END IF;
  IF p_decision NOT IN ('uphold', 'dismiss') THEN
    RETURN jsonb_build_object('status', 'Report.bad_decision');
  END IF;
  SELECT * INTO v_q FROM questions_table WHERE questions_id = p_questions_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Report.not_found'); END IF;
  IF v_q.questions_pulled_at IS NOT NULL THEN RETURN jsonb_build_object('status', 'Report.decided'); END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each_text(v_q.questions_created_by) c WHERE c.value = v_user::text)
     OR EXISTS (SELECT 1 FROM jsonb_each_text(v_q.questions_reviewed_by) c WHERE c.value = v_user::text)
     OR EXISTS (SELECT 1 FROM _correction_pools(p_questions_id) p(pools_id)
                JOIN pools_members_table m ON m.pools_id = p.pools_id AND m.users_id = v_user) THEN
    RETURN jsonb_build_object('status', 'Report.conflict');
  END IF;

  IF p_decision = 'dismiss' THEN
    UPDATE answer_report_table SET report_status = 'dismissed', decided_at = now(), decided_by = v_user
    WHERE questions_id = p_questions_id AND report_status = 'open';
    UPDATE questions_table SET questions_suspended_at = NULL WHERE questions_id = p_questions_id;
    RETURN jsonb_build_object('status', 'Report.dismissed');
  END IF;

  -- Uphold.
  v_creator := NULLIF((SELECT value FROM jsonb_each_text(v_q.questions_created_by) LIMIT 1), '')::uuid;
  v_reviewer := NULLIF((SELECT value FROM jsonb_each_text(v_q.questions_reviewed_by) LIMIT 1), '')::uuid;
  UPDATE questions_table SET questions_pulled_at = now(), questions_suspended_at = COALESCE(questions_suspended_at, now())
  WHERE questions_id = p_questions_id;
  INSERT INTO question_correction_table (questions_id, decided_by, note, creator_id, reviewer_id)
  VALUES (p_questions_id, v_user, NULLIF(btrim(COALESCE(p_note, '')), ''), v_creator, v_reviewer)
  RETURNING correction_id INTO v_cid;

  -- The reporters' play credit.
  FOR rec IN SELECT answer_report_id, users_id FROM answer_report_table
             WHERE questions_id = p_questions_id AND report_status = 'open' FOR UPDATE LOOP
    v_code := public._play_credit(rec.users_id, 100, 'REPORT', now() + interval '7 days', 'REPORT');
    UPDATE answer_report_table SET report_status = 'upheld', decided_at = now(), decided_by = v_user,
           reward_code_id = (v_code->>'redeem_code_id')::uuid
    WHERE answer_report_id = rec.answer_report_id;
    v_credits := v_credits + 1;
  END LOOP;

  -- Settled paid games, re-ranked without the question.
  FOR rec IN
    SELECT p.pools_id, r.users_id, r.old_rank, r.new_rank, r.old_price, r.new_price,
           GREATEST(r.new_price - r.old_price, 0) AS diff,
           EXISTS (SELECT 1 FROM prize_hold_table h WHERE h.pools_id = p.pools_id AND h.users_id = r.users_id AND h.hold_status IN ('held', 'voided')) AS held
    FROM _correction_pools(p_questions_id) p(pools_id), LATERAL _correction_ranks(p.pools_id, p_questions_id) r
  LOOP
    IF rec.diff <= 0 THEN CONTINUE; END IF;
    IF rec.held THEN
      INSERT INTO question_correction_pay_table (correction_id, pools_id, users_id, old_rank, new_rank, old_price, new_price, amount, pay_status)
      VALUES (v_cid, rec.pools_id, rec.users_id, rec.old_rank, rec.new_rank, rec.old_price, rec.new_price, rec.diff, 'skipped_hold');
      CONTINUE;
    END IF;
    tid := NULL;
    SELECT * INTO rp FROM create_or_get_academix_profile(rec.users_id);
    SELECT * INTO sp FROM create_or_get_wallet_profile(rec.users_id, '', '', '', '');
    IF rp IS NOT NULL AND sp IS NOT NULL THEN
      SELECT * INTO tx FROM handle_user_payment(rec.users_id, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid,
                                                rec.diff, 'TransactionType.participation', 'en', '', '', '', '');
      IF tx->>'status' = 'Payment.success' THEN tid := (tx->'transaction_details'->>'transaction_id')::uuid; END IF;
    END IF;
    IF tid IS NULL THEN
      INSERT INTO question_correction_pay_table (correction_id, pools_id, users_id, old_rank, new_rank, old_price, new_price, amount, pay_status)
      VALUES (v_cid, rec.pools_id, rec.users_id, rec.old_rank, rec.new_rank, rec.old_price, rec.new_price, rec.diff, 'failed');
      CONTINUE;
    END IF;
    UPDATE transaction_table SET pools_id = rec.pools_id WHERE transaction_id = tid;
    UPDATE pools_members_table SET pools_members_paid_amount = COALESCE(pools_members_paid_amount, 0) + rec.diff
    WHERE pools_id = rec.pools_id AND users_id = rec.users_id;
    UPDATE pools_table
    SET pools_members_paid = COALESCE(pools_members_paid, 0) + rec.diff,
        pools_platform_kept = CASE WHEN pools_platform_kept IS NULL THEN NULL ELSE pools_platform_kept - rec.diff END
    WHERE pools_id = rec.pools_id;
    INSERT INTO question_correction_pay_table (correction_id, pools_id, users_id, old_rank, new_rank, old_price, new_price, amount, pay_status, transaction_id)
    VALUES (v_cid, rec.pools_id, rec.users_id, rec.old_rank, rec.new_rank, rec.old_price, rec.new_price, rec.diff, 'paid', tid);
    v_paid := v_paid + 1;
    v_total := v_total + rec.diff;
  END LOOP;
  SELECT count(*) INTO v_games FROM _correction_pools(p_questions_id);
  UPDATE question_correction_table SET pools_checked = v_games, members_paid = v_paid, total_paid = v_total, credits_given = v_credits
  WHERE correction_id = v_cid;
  RETURN jsonb_build_object('status', 'Report.upheld', 'games', v_games, 'players_paid', v_paid, 'total', v_total, 'credits', v_credits);
END;
$function$;

REVOKE ALL ON FUNCTION public._correction_ranks(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._correction_pools(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.report_answer(text, uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.report_answer(text, uuid, uuid, text, text) TO authenticated;
REVOKE ALL ON FUNCTION public.answer_reports(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.answer_reports(text) TO authenticated;
REVOKE ALL ON FUNCTION public.answer_report_preview(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.answer_report_preview(text, uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.answer_report_decide(text, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.answer_report_decide(text, uuid, text, text) TO authenticated;

DO $test$
DECLARE v_pool uuid; v_q uuid; v_members uuid[]; v_admin uuid; r jsonb; v_same int; v_rank_ok boolean;
        v_bal_before numeric; v_bal_after numeric; v_pre jsonb; v_out jsonb; v_other_q uuid;
BEGIN
  -- 1. Removing a question nobody got right changes no rank; the ranks are a permutation.
  SELECT pt.pools_id INTO v_pool FROM pools_table pt
  WHERE pt.pools_rewarded_at IS NOT NULL AND COALESCE(pt.pools_total_amount, 0) > 0
    AND (SELECT count(*) FROM pools_members_table m WHERE m.pools_id = pt.pools_id) >= 2
    AND EXISTS (SELECT 1 FROM pools_question_table q WHERE q.pools_id = pt.pools_id)
  ORDER BY pt.pools_rewarded_at DESC LIMIT 1;
  SELECT pqt.questions_id INTO v_q FROM pools_question_table pqt WHERE pqt.pools_id = v_pool
  ORDER BY (SELECT count(*) FROM question_tracker_table t WHERE t.pools_question_id = pqt.pools_question_id AND t.question_tracker_question_status = 'Question.completed') DESC LIMIT 1;
  SELECT count(*) INTO v_same FROM _correction_ranks(v_pool, v_q);
  IF v_same <> (SELECT count(*) FROM pools_members_table WHERE pools_id = v_pool) THEN RAISE EXCEPTION 'TEST: ranks % members', v_same; END IF;
  IF (SELECT count(DISTINCT new_rank) FROM _correction_ranks(v_pool, v_q)) <> v_same THEN RAISE EXCEPTION 'TEST: ranks not distinct'; END IF;
  SELECT pqt.questions_id INTO v_other_q FROM pools_question_table pqt WHERE pqt.pools_id = v_pool
    AND NOT EXISTS (SELECT 1 FROM question_tracker_table t WHERE t.pools_question_id = pqt.pools_question_id AND t.question_tracker_question_status = 'Question.completed') LIMIT 1;
  IF v_other_q IS NOT NULL AND EXISTS (SELECT 1 FROM _correction_ranks(v_pool, v_other_q) WHERE old_rank <> new_rank) THEN
    RAISE EXCEPTION 'TEST: a question nobody got right moved ranks';
  END IF;

  -- 2. Reports: members only, once each, the third pauses it.
  SELECT array_agg(users_id) INTO v_members FROM pools_members_table WHERE pools_id = v_pool;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', (SELECT users_id FROM users_table WHERE users_id <> ALL (v_members) LIMIT 1), 'role', 'authenticated')::text, true);
  IF report_answer('en', v_q, v_pool, 'Report.wrong_answer', NULL)->>'status' <> 'Report.not_allowed' THEN RAISE EXCEPTION 'TEST: a stranger reported'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_members[1], 'role', 'authenticated')::text, true);
  IF report_answer('en', v_q, v_pool, 'Report.other', 'x')->>'status' <> 'Report.need_note' THEN RAISE EXCEPTION 'TEST: other needs words'; END IF;
  r := report_answer('en', v_q, v_pool, 'Report.wrong_answer', 'The answer changed last season.');
  IF r->>'status' <> 'Report.sent' THEN RAISE EXCEPTION 'TEST: report %', r; END IF;
  IF report_answer('en', v_q, v_pool, 'Report.wrong_answer', NULL)->>'status' <> 'Report.already' THEN RAISE EXCEPTION 'TEST: twice'; END IF;
  IF NOT (quiz_review('en', v_pool)->'questions' @> jsonb_build_array(jsonb_build_object('questions_id', v_q, 'reported', true))) THEN RAISE EXCEPTION 'TEST: review does not show reported'; END IF;
  -- two more reporters (inserted directly: the pool may have only two members)
  INSERT INTO answer_report_table (questions_id, users_id, pools_id, reason) SELECT v_q, u.users_id, NULL, 'Report.wrong_answer'
  FROM users_table u WHERE u.users_id <> ALL (v_members) LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_members[2], 'role', 'authenticated')::text, true);
  r := report_answer('en', v_q, v_pool, 'Report.two_answers', NULL);
  IF NOT (r->>'paused')::boolean THEN RAISE EXCEPTION 'TEST: third report did not pause: %', r; END IF;
  IF EXISTS (SELECT 1 FROM get_accepted_questions(v_members[2], (SELECT topics_id FROM questions_table WHERE questions_id = v_q), 'en', 'NG', '', '', 'Approval.approved', true, 'Question.completed') g WHERE g.questions_id = v_q) THEN
    RAISE EXCEPTION 'TEST: a paused question is still offered to paid games';
  END IF;

  -- 3. Administrator: list, preview, uphold (pays the top-ups, gives the credits, pulls the question).
  SELECT ut.users_id INTO v_admin FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id
  WHERE rt.roles_checker = 'Roles.administrator' AND ut.users_id <> ALL (v_members) LIMIT 1;
  IF v_admin IS NULL THEN RAISE EXCEPTION 'TEST: no administrator outside the pool'; END IF;
  -- the test: as if the administrator wrote/reviewed nothing here
  UPDATE questions_table SET questions_created_by = '{}'::jsonb, questions_reviewed_by = '{}'::jsonb WHERE questions_id = v_q
    AND (questions_created_by::text LIKE '%' || v_admin || '%' OR questions_reviewed_by::text LIKE '%' || v_admin || '%');
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_members[1], 'role', 'authenticated')::text, true);
  IF answer_reports('en')->>'status' <> 'Report.not_allowed' THEN RAISE EXCEPTION 'TEST: a player saw the reports'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  r := answer_reports('en');
  IF NOT (r->'questions' @> jsonb_build_array(jsonb_build_object('questions_id', v_q))) THEN RAISE EXCEPTION 'TEST: list %', left(r::text, 300); END IF;
  v_pre := answer_report_preview('en', v_q);
  r := answer_report_decide('en', v_q, 'uphold', 'dry run');
  IF r->>'status' <> 'Report.upheld' THEN RAISE EXCEPTION 'TEST: uphold %', r; END IF;
  IF (r->>'credits')::int <> 3 THEN RAISE EXCEPTION 'TEST: credits %', r; END IF;
  IF (r->>'total')::numeric <> (v_pre->>'total')::numeric THEN RAISE EXCEPTION 'TEST: paid % but preview said %', r->>'total', v_pre->>'total'; END IF;
  IF (SELECT questions_pulled_at FROM questions_table WHERE questions_id = v_q) IS NULL THEN RAISE EXCEPTION 'TEST: not pulled'; END IF;
  IF answer_report_decide('en', v_q, 'uphold', NULL)->>'status' <> 'Report.decided' THEN RAISE EXCEPTION 'TEST: decided twice'; END IF;
  IF (SELECT count(*) FROM redeem_code_table WHERE redeem_code_source = 'REPORT' AND redeem_code_amount = 100) < 3 THEN RAISE EXCEPTION 'TEST: credits not written'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK pool=% games=% paid=% total=% credits=% preview_total=%', left(v_pool::text, 8), r->>'games', r->>'players_paid', r->>'total', r->>'credits', v_pre->>'total';
END
$test$;
ROLLBACK;
