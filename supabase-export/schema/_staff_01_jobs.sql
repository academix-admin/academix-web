-- _staff_01_jobs: the team can have people who are not administrators (owner, 29 Dec 2026). An administrator gives a person jobs; the database
-- lets them see and decide only those, and only after both steps of signing in: their password, then a code sent to their email.
-- Jobs: help (messages, as before: help_agent_table), creators (verified marks, quizzes asking for a check), questions (reported answers),
-- adverts, numbers (how Academix grows). Prizes, the question bank, money and the team itself stay with administrators.
BEGIN;
CREATE TABLE public.staff_table (
  users_id uuid PRIMARY KEY REFERENCES public.users_table (users_id) ON DELETE CASCADE,
  jobs     text[] NOT NULL CHECK (jobs <@ ARRAY['creators', 'questions', 'adverts', 'numbers']),
  active   boolean NOT NULL DEFAULT true,
  since    timestamptz NOT NULL DEFAULT now()
);
-- Every change to the team, kept for good.
CREATE TABLE public.staff_change_table (
  staff_change_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  users_id uuid NOT NULL, jobs text[] NOT NULL, changed_by uuid NOT NULL, changed_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.staff_pass_table (users_id uuid PRIMARY KEY REFERENCES public.users_table (users_id) ON DELETE CASCADE, password_at timestamptz NOT NULL);
ALTER TABLE public.staff_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.staff_change_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.staff_pass_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.staff_table, public.staff_change_table, public.staff_pass_table FROM anon, authenticated;

-- How this sign-in was proved, as Supabase signs it into the token: 'password', 'otp' (a code), 'oauth'.
CREATE FUNCTION public._signed_by(p_how text) RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $f$
  SELECT coalesce(auth.jwt() -> 'amr' @> jsonb_build_array(jsonb_build_object('method', p_how)), false) $f$;
-- May the person asking do this job? An administrator may do all of them.
CREATE FUNCTION public._may(p_job text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT auth.uid() IS NOT NULL AND (_is_examiner(auth.uid()) OR (_signed_by('otp') AND EXISTS (
    SELECT 1 FROM staff_table s JOIN staff_pass_table p USING (users_id) WHERE s.users_id = auth.uid() AND s.active AND p_job = ANY (s.jobs) AND p.password_at > now() - interval '12 hours'))) $f$;
-- The first step is done: the password was right. Says whether this person is on the team at all.
CREATE FUNCTION public.staff_step() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v uuid := auth.uid();
BEGIN
  IF v IS NULL OR NOT (_is_help_agent(v) OR EXISTS (SELECT 1 FROM staff_table WHERE users_id = v AND active)) THEN RETURN '{"status": "Staff.not_allowed"}'; END IF;
  IF NOT _signed_by('password') THEN RETURN '{"status": "Staff.password_needed"}'; END IF;
  INSERT INTO staff_pass_table VALUES (v, now()) ON CONFLICT (users_id) DO UPDATE SET password_at = now();
  RETURN '{"status": "Staff.ok"}';
END $f$;
-- The whole team, for an administrator.
CREATE FUNCTION public.staff_list() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT CASE WHEN NOT _is_examiner(auth.uid()) THEN '{"status": "Staff.not_allowed"}'::jsonb ELSE jsonb_build_object('status', 'Staff.ok', 'items', coalesce((
    SELECT jsonb_agg(jsonb_build_object('id', u.users_id, 'name', u.users_names, 'username', u.users_username, 'image', u.users_image, 'admin', x.admin, 'me', u.users_id = auth.uid(), 'jobs', to_jsonb(x.jobs), 'last', p.password_at) ORDER BY x.admin DESC, u.users_names)
      FROM (SELECT y.id, bool_or(y.admin) AS admin, array_agg(DISTINCT y.job) FILTER (WHERE y.job IS NOT NULL) AS jobs FROM (
              SELECT a.users_id AS id, true AS admin, NULL::text AS job FROM users_table a JOIN roles_table r USING (roles_id) WHERE r.roles_checker = 'Roles.administrator'
              UNION ALL SELECT s.users_id, false, j FROM staff_table s, unnest(s.jobs) j WHERE s.active
              UNION ALL SELECT h.users_id, false, 'help' FROM help_agent_table h WHERE h.active) y GROUP BY y.id) x
      JOIN users_table u ON u.users_id = x.id LEFT JOIN staff_pass_table p ON p.users_id = x.id), '[]')) END $f$;
-- Who has this username? Shown with their picture before they are given anything.
CREATE FUNCTION public.staff_find(p_username text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT CASE WHEN NOT _is_examiner(auth.uid()) THEN '{"status": "Staff.not_allowed"}'::jsonb ELSE coalesce((
    SELECT jsonb_build_object('status', 'Staff.ok', 'id', users_id, 'name', users_names, 'username', users_username, 'image', users_image, 'admin', _is_examiner(users_id))
      FROM users_table WHERE lower(ltrim(users_username, '@')) = lower(btrim(p_username, ' @'))), '{"status": "Staff.no_person"}') END $f$;
-- Give a person these jobs and no others; none at all takes them off the team at once.
CREATE FUNCTION public.staff_save(p_username text, p_jobs text[]) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v users_table; v_jobs text[] := ARRAY(SELECT DISTINCT j FROM unnest(coalesce(p_jobs, '{}')) j ORDER BY 1); v_desk text[]; r jsonb;
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Staff.not_allowed"}'; END IF;
  IF NOT v_jobs <@ ARRAY['help', 'creators', 'questions', 'adverts', 'numbers'] THEN RETURN '{"status": "Staff.bad_job"}'; END IF;
  SELECT * INTO v FROM users_table WHERE lower(ltrim(users_username, '@')) = lower(btrim(p_username, ' @'));
  IF v.users_id IS NULL THEN RETURN '{"status": "Staff.no_person"}'; END IF;
  IF _is_examiner(v.users_id) THEN RETURN '{"status": "Staff.is_admin"}'; END IF;   -- they may do everything already
  IF v.users_dob::date > (now() - interval '18 years')::date AND cardinality(v_jobs) > 0 THEN RETURN '{"status": "Staff.too_young"}'; END IF;
  IF cardinality(v_jobs) > 0 AND NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = v.users_id AND a.email ~ '@') THEN RETURN '{"status": "Staff.no_email"}'; END IF;   -- the second step is a code by email
  v_desk := array_remove(v_jobs, 'help');
  INSERT INTO staff_table (users_id, jobs, active) VALUES (v.users_id, v_desk, cardinality(v_desk) > 0) ON CONFLICT (users_id) DO UPDATE SET jobs = excluded.jobs, active = excluded.active;
  IF 'help' = ANY (v_jobs) OR EXISTS (SELECT 1 FROM help_agent_table WHERE users_id = v.users_id AND active) THEN
    r := help_agent_save(v.users_username, NULL, 'help' = ANY (v_jobs));
    IF r ->> 'status' <> 'Tell.ok' THEN RAISE EXCEPTION 'staff_help_%', r ->> 'status'; END IF;
  END IF;
  INSERT INTO staff_change_table (users_id, jobs, changed_by) VALUES (v.users_id, v_jobs, auth.uid());
  RETURN jsonb_build_object('status', 'Staff.ok', 'id', v.users_id, 'name', v.users_names);
END $f$;

CREATE OR REPLACE FUNCTION public.verify_queue(p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._may('creators') THEN RETURN '{"status": "Verify.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Verify.ok', 'waiting', (SELECT count(*) FROM verify_request_table WHERE status = 'waiting'),
    'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', r.verify_request_id, 'kind', r.kind, 'link', r.link, 'number', r.number, 'at', r.created_at, 'code', _verify_code(r.users_id),
        'user', r.users_id, 'name', u.users_names, 'username', u.users_username, 'image', u.users_image, 'mine', r.users_id = auth.uid(),
        'followers', (SELECT count(*) FROM users_followers_table f WHERE f.users_creator_id = r.users_id), 'quizzes', (SELECT count(*) FROM feed_quiz_table f WHERE f.maker = r.users_id AND f.hidden_at IS NULL),
        'declined', (SELECT count(*) FROM verify_request_table o WHERE o.users_id = r.users_id AND o.status = 'declined')) ORDER BY r.created_at)
      FROM (SELECT * FROM verify_request_table WHERE status = 'waiting' ORDER BY created_at LIMIT greatest(1, least(coalesce(p_limit, 20), 50))) r JOIN users_table u USING (users_id)), '[]'));
END $function$;

CREATE OR REPLACE FUNCTION public.verify_decide(p_request uuid, p_ok boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := auth.uid(); r verify_request_table;
BEGIN
  IF NOT public._may('creators') THEN RETURN '{"status": "Verify.not_allowed"}'; END IF;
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
END $function$;

CREATE OR REPLACE FUNCTION public.feed_ask_queue(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._may('creators') THEN RETURN '{"status": "Feed.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Feed.ok', 'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', f.share_quiz_id, 'title', s.share_quiz_title, 'topic', f.feed_topic, 'scene', f.scene, 'username', u.users_username, 'seal', _seal(f.maker),
      'questions', (SELECT jsonb_agg(jsonb_build_object('body', q.share_question_body, 'note', q.share_question_note, 'options',
          (SELECT jsonb_agg(jsonb_build_object('text', o.share_option_body, 'correct', o.share_option_is_correct) ORDER BY o.share_option_position) FROM share_option_table o WHERE o.share_question_id = q.share_question_id)) ORDER BY q.share_question_position)
        FROM share_question_table q WHERE q.share_quiz_id = f.share_quiz_id)) ORDER BY f.ask_at)
    FROM (SELECT * FROM feed_quiz_table WHERE ask_at IS NOT NULL AND ask_no_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL AND maker <> auth.uid() ORDER BY ask_at LIMIT greatest(1, least(coalesce(p_limit, 10), 30))) f
    JOIN share_quiz_table s USING (share_quiz_id) JOIN users_table u ON u.users_id = f.maker), '[]'));
END $function$;

CREATE OR REPLACE FUNCTION public.feed_ask_decide(p_quiz uuid, p_ok boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := auth.uid(); f feed_quiz_table;
BEGIN
  IF NOT public._may('creators') THEN RETURN '{"status": "Feed.not_allowed"}'; END IF;
  UPDATE feed_quiz_table SET checked_at = CASE WHEN p_ok THEN now() END, checked_by = CASE WHEN p_ok THEN v_uid END, ask_no_at = CASE WHEN NOT p_ok THEN now() END
   WHERE share_quiz_id = p_quiz AND p_ok IS NOT NULL AND ask_at IS NOT NULL AND ask_no_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL AND maker <> v_uid RETURNING * INTO f;
  IF NOT FOUND THEN RETURN '{"status": "Feed.gone"}'; END IF;
  PERFORM _notify(f.maker, CASE WHEN p_ok THEN 'quiz_checked' ELSE 'quiz_not_checked' END, 'ask:' || p_quiz, jsonb_build_object('quiz', p_quiz, 'title', (SELECT share_quiz_title FROM share_quiz_table WHERE share_quiz_id = p_quiz)));
  RETURN '{"status": "Feed.ok"}';
END $function$;

CREATE OR REPLACE FUNCTION public.feed_take_down(p_quiz uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account();
BEGIN
  UPDATE feed_quiz_table SET hidden_at = now(), hidden_why = CASE WHEN maker = v_uid THEN 'maker' ELSE 'examiner' END
   WHERE share_quiz_id = p_quiz AND hidden_at IS NULL AND (maker = v_uid OR public._may('creators'));
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Feed.ok' ELSE 'Feed.gone' END);
END $function$;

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
  IF NOT public._may('questions') THEN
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
  IF NOT public._may('questions') THEN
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

CREATE OR REPLACE FUNCTION public.answer_report_decide(p_locale text, p_questions_id uuid, p_decision text, p_note text DEFAULT NULL::text)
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
  IF NOT public._may('questions') THEN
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

  -- [_staff_01] re-ranking a settled paid game pays people: an administrator decides that one.
  IF NOT public._is_examiner(v_user) AND EXISTS (SELECT 1 FROM _correction_pools(p_questions_id)) THEN RETURN jsonb_build_object('status', 'Report.needs_admin'); END IF;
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

CREATE OR REPLACE FUNCTION public.advert_review_queue()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._may('adverts') THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Advert.ok', 'adverts', coalesce((SELECT jsonb_agg(jsonb_build_object('campaign_id', c.campaign_id, 'title', c.title, 'body', c.body,
      'advertiser', c.advertiser, 'owner', (SELECT users_username FROM users_table u WHERE u.users_id = c.owner_id), 'image_url', c.image_url, 'link_url', c.link_url,
      'cta', c.cta, 'category', c.category, 'placement', c.placement, 'pricing', c.pricing, 'bid', c.bid, 'min_age', c.min_age, 'max_age', c.max_age,
      'reports', c.reports, 'review_note', c.review_note, 'created_at', c.created_at,
      'reasons', (SELECT coalesce(jsonb_agg(r.reason ORDER BY r.created_at DESC), '[]'::jsonb) FROM advert_report_table r WHERE r.campaign_id = c.campaign_id)) ORDER BY c.updated_at)
    FROM advert_campaign_table c WHERE c.review_status = 'waiting'), '[]'::jsonb));
END $function$;

CREATE OR REPLACE FUNCTION public.advert_review(p_campaign uuid, p_decision text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._may('adverts') THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  IF p_decision NOT IN ('approved', 'rejected') OR (p_decision = 'rejected' AND coalesce(trim(p_note), '') = '') THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  UPDATE advert_campaign_table SET review_status = p_decision, review_note = nullif(trim(coalesce(p_note, '')), ''), reviewed_by = auth.uid(),
         reports = CASE WHEN p_decision = 'approved' THEN 0 ELSE reports END, updated_at = now()
   WHERE campaign_id = p_campaign;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  IF p_decision = 'approved' THEN DELETE FROM advert_report_table WHERE campaign_id = p_campaign; END IF;
  RETURN jsonb_build_object('status', 'Advert.reviewed');
END $function$;

CREATE OR REPLACE FUNCTION public.growth_stats(p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal', 'auth'
AS $function$
DECLARE v_since timestamptz := now() - make_interval(days => LEAST(GREATEST(COALESCE(p_days, 30), 1), 365));
        v_active int; v_new int; v_invited int; v_guests int; v_claimed int;
BEGIN
  IF NOT public._may('numbers') THEN RETURN jsonb_build_object('status', 'Growth.not_allowed'); END IF;
  SELECT count(DISTINCT u) INTO v_active FROM (
    SELECT m.users_id AS u FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id
    WHERE p.pools_created_at ~ '^\d{4}-' AND p.pools_created_at::timestamptz >= v_since
    UNION SELECT r.users_id FROM practice_round_table r WHERE r.started_at >= v_since
    UNION SELECT a.share_attempt_player FROM share_attempt_table a WHERE NOT a.share_attempt_guest AND a.share_attempt_started >= v_since
    UNION SELECT q.share_quiz_owner FROM share_quiz_table q WHERE q.share_quiz_created_at >= v_since) s;
  SELECT count(*), count(*) FILTER (WHERE users_referred_id IS NOT NULL) INTO v_new, v_invited
  FROM users_table WHERE users_created_at ~ '^\d{4}-' AND users_created_at::timestamptz >= v_since;
  SELECT count(*) INTO v_guests FROM auth.users WHERE is_anonymous AND created_at >= v_since;
  SELECT count(*) INTO v_claimed FROM share_claim_table WHERE share_claim_used >= v_since;
  RETURN jsonb_build_object(
    'status', 'Growth.ok', 'days', LEAST(GREATEST(COALESCE(p_days, 30), 1), 365),
    'active', v_active, 'new_accounts', v_new, 'invited', v_invited,
    'per_100', CASE WHEN v_active > 0 THEN round(v_invited * 100.0 / v_active, 1) ELSE 0 END,
    'guests', v_guests, 'guests_signed_up', v_claimed,
    'top', COALESCE((SELECT jsonb_agg(x.j ORDER BY x.n DESC) FROM (
        SELECT jsonb_build_object('who', get_user_fields(u.users_referred_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
                 'brought', count(*),
                 'played', count(*) FILTER (WHERE EXISTS (SELECT 1 FROM pools_members_table m WHERE m.users_id = u.users_id))) AS j,
               count(*) AS n
        FROM users_table u
        WHERE u.users_referred_id IS NOT NULL AND u.users_created_at ~ '^\d{4}-' AND u.users_created_at::timestamptz >= v_since
        GROUP BY u.users_referred_id ORDER BY count(*) DESC LIMIT 20) x), '[]'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.help_me()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('new', (SELECT count(*) FROM tell_us_table t WHERE users_id = auth.uid() AND _tell_new(t)), 'last', tell_us_mine() -> 'items' -> 0,
    'agent', _is_help_agent(auth.uid()), 'admin', _is_examiner(auth.uid()), 'jobs', coalesce((SELECT to_jsonb(jobs) FROM staff_table WHERE users_id = auth.uid() AND active), '[]'), 'duty', coalesce((SELECT on_duty FROM help_agent_table WHERE users_id = auth.uid() AND active), false),
    'listed', EXISTS (SELECT 1 FROM help_agent_table WHERE users_id = auth.uid() AND active), 'waiting', CASE WHEN _is_help_agent(auth.uid()) THEN (SELECT count(*) FROM tell_us_table WHERE state = 'open') END) $function$;
-- [_staff_01] usernames are stored with their @: it was looked up without, so nobody was ever found.
CREATE OR REPLACE FUNCTION public.help_agent_save(p_username text, p_name text DEFAULT NULL::text, p_active boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v uuid; v_name text;
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT users_id, coalesce(nullif(btrim(p_name), ''), split_part(btrim(users_names), ' ', 1)) INTO v, v_name FROM users_table WHERE lower(ltrim(users_username, '@')) = lower(btrim(p_username, ' @'));
  IF v IS NULL THEN RETURN '{"status": "Tell.no_person"}'; END IF;
  IF char_length(v_name) NOT BETWEEN 2 AND 30 THEN RETURN '{"status": "Tell.short"}'; END IF;
  INSERT INTO help_agent_table (users_id, shown_name, active, added_by) VALUES (v, v_name, p_active, auth.uid())
  ON CONFLICT (users_id) DO UPDATE SET shown_name = CASE WHEN nullif(btrim(p_name), '') IS NULL THEN help_agent_table.shown_name ELSE excluded.shown_name END, active = excluded.active, on_duty = help_agent_table.on_duty AND excluded.active;
  -- Someone who leaves holds nothing: their messages wait for the team again.
  IF NOT p_active THEN UPDATE tell_us_table SET taken_by = NULL, taken_at = NULL WHERE taken_by = v AND state <> 'done'; END IF;
  RETURN jsonb_build_object('status', 'Tell.ok', 'id', v, 'name', v_name);
END $function$;

REVOKE ALL ON FUNCTION public._signed_by(text), public._may(text) FROM public, anon, authenticated;
REVOKE ALL ON FUNCTION public.staff_step(), public.staff_list(), public.staff_find(text), public.staff_save(text, text[]) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.staff_step(), public.staff_list(), public.staff_find(text), public.staff_save(text, text[]) TO authenticated, service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
