-- =====================================================================================
-- Earned roles (ACADEMIX_PLAN.md Part VIII section 3). PREPARED, NOT APPLIED.
--
-- Roles are earned, not bought. The ladder, the role weights, the role pool and the payout
-- formulas do not change. Only how a person moves up does:
--   * role_requirements: per role, HOW it is reached (sign-up, earned, verified by staff,
--     invited by staff) and the RULES to meet. Config, not code; thresholds are holding
--     defaults for the owner to set.
--   * role_grants: an append-only record of every role a person was given and why.
--   * role_requests: the queue for roles staff must verify (teacher, parent, institution,
--     organisation, celebrity).
--   * get_role_ladder / claim_role: the caller's progress and the claim. Identity comes from
--     the JWT (gate_check), never from a parameter.
--   * decide_role_request / staff_grant_role: staff (manager, administrator) only.
--   * fetch_roles now returns only the sign-up roles (today: student), so every client,
--     old builds included, can only sign up as a student. check_role_verification refuses
--     any other role at sign-up, so a crafted request cannot create a paid-role account.
--   * fetch_user_activation_status: a role held through a grant counts as active. The
--     student and legacy buy-in rules are unchanged, so existing accounts keep their state.
--   * Features.buy_in is switched off. make_payment checks it through gate_check BEFORE any
--     money moves, so no new buy-in can start. The previous value is saved for the rollback.
--
-- Run as postgres in the SQL editor AFTER 01_precheck.sql. One transaction: it applies fully
-- or not at all. Its pre-assertions refuse to run twice, or against function bodies that
-- differ from the reviewed mirror (03_rollback.sql restores exactly those bodies).
-- =====================================================================================

BEGIN;

-- ---- Pre-assertions -------------------------------------------------------------------
DO $pre$
DECLARE
  v_md5 text;
BEGIN
  IF to_regclass('public.role_requirements') IS NOT NULL THEN
    RAISE EXCEPTION 'earned roles is already applied (public.role_requirements exists)';
  END IF;
  IF to_regprocedure('public.gate_check(text,text,uuid,text,inet)') IS NULL THEN
    RAISE EXCEPTION 'public.gate_check(text,text,uuid,text,inet) not found; send 01_precheck.sql output for review';
  END IF;
  IF to_regprocedure('public.translate(jsonb,text,text[])') IS NULL THEN
    RAISE EXCEPTION 'public.translate(jsonb,text,text[]) not found; send 01_precheck.sql output for review';
  END IF;

  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = to_regprocedure('public.fetch_roles(text)');
  IF v_md5 IS DISTINCT FROM '7a21a24cecac5f275df1383438cd75a3' THEN
    RAISE EXCEPTION 'fetch_roles(text) differs from the reviewed mirror (md5 %); send 01 output for review', v_md5;
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = to_regprocedure('public.fetch_user_activation_status(uuid)');
  IF v_md5 IS DISTINCT FROM '113ad60c7e61f4d5be464632dc9c4512' THEN
    RAISE EXCEPTION 'fetch_user_activation_status(uuid) differs from the reviewed mirror (md5 %); send 01 output for review', v_md5;
  END IF;
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = to_regprocedure('public.check_role_verification(uuid,uuid)');
  IF v_md5 IS DISTINCT FROM '42b59c5b657043054378ac8c37b21a9d' THEN
    RAISE EXCEPTION 'check_role_verification(uuid,uuid) differs from the reviewed mirror (md5 %); send 01 output for review', v_md5;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.roles_table WHERE roles_checker = 'Roles.student' AND roles_is_public) THEN
    RAISE EXCEPTION 'no public Roles.student row; sign-up would have no role';
  END IF;
END
$pre$;

-- ---- State the rollback needs -----------------------------------------------------------
CREATE TABLE public._earned_roles_migration (key text PRIMARY KEY, value jsonb);
ALTER TABLE public._earned_roles_migration ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public._earned_roles_migration FROM PUBLIC, anon, authenticated;
INSERT INTO public._earned_roles_migration (key, value)
SELECT 'features_buy_in_active', to_jsonb(ft.features_active)
FROM public.features_table ft WHERE ft.features_checker = 'Features.buy_in';
INSERT INTO public._earned_roles_migration (key, value) VALUES ('applied_at', to_jsonb(now()));

-- ---- Tables ------------------------------------------------------------------------------
CREATE TABLE public.role_requirements (
  roles_id uuid PRIMARY KEY REFERENCES public.roles_table(roles_id) ON DELETE CASCADE,
  role_requirements_route text NOT NULL
    CHECK (role_requirements_route IN ('RoleRoute.signup', 'RoleRoute.earn', 'RoleRoute.verify', 'RoleRoute.invite')),
  role_requirements_rules jsonb NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(role_requirements_rules) = 'array'),
  role_requirements_updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.role_requirements IS
  'How each role is reached and the rules to meet (ACADEMIX_PLAN Part VIII 3.2). Thresholds are config; edit rows, not code.';

-- Append-only, like the ledger. No foreign key on users_id: account deletion (Part VII) must
-- decide what happens to this history explicitly, never by a silent cascade.
CREATE TABLE public.role_grants (
  role_grants_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  roles_id_from uuid,
  roles_id_to uuid NOT NULL REFERENCES public.roles_table(roles_id),
  role_grants_reason text NOT NULL
    CHECK (role_grants_reason IN ('RoleGrant.earned', 'RoleGrant.verified', 'RoleGrant.invited')),
  role_grants_evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  role_grants_by uuid,
  role_grants_note text CHECK (length(role_grants_note) <= 1000),
  role_grants_created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON public.role_grants (users_id, role_grants_created_at DESC);

CREATE OR REPLACE FUNCTION public.role_grants_append_only() RETURNS trigger
LANGUAGE plpgsql AS $f$
BEGIN
  RAISE EXCEPTION 'role_grants is append-only: % is not allowed', TG_OP USING errcode = '42501';
END
$f$;
CREATE TRIGGER role_grants_no_update_delete BEFORE UPDATE OR DELETE ON public.role_grants
  FOR EACH ROW EXECUTE FUNCTION public.role_grants_append_only();
CREATE TRIGGER role_grants_no_truncate BEFORE TRUNCATE ON public.role_grants
  FOR EACH STATEMENT EXECUTE FUNCTION public.role_grants_append_only();

CREATE TABLE public.role_requests (
  role_requests_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  roles_id uuid NOT NULL REFERENCES public.roles_table(roles_id),
  role_requests_status text NOT NULL DEFAULT 'RoleRequest.pending'
    CHECK (role_requests_status IN ('RoleRequest.pending', 'RoleRequest.approved', 'RoleRequest.rejected')),
  role_requests_note text CHECK (length(role_requests_note) <= 1000),
  role_requests_evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  role_requests_decided_by uuid,
  role_requests_decision_note text CHECK (length(role_requests_decision_note) <= 1000),
  role_requests_created_at timestamptz NOT NULL DEFAULT now(),
  role_requests_decided_at timestamptz
);
-- One open request per person at a time.
CREATE UNIQUE INDEX ON public.role_requests (users_id) WHERE role_requests_status = 'RoleRequest.pending';

-- Access: role_requirements is public information (anyone can read the ladder, including at
-- sign-up). The other two are reached only through the SECURITY DEFINER functions below.
ALTER TABLE public.role_requirements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_grants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.role_requirements, public.role_grants, public.role_requests FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.role_requirements TO anon, authenticated;
CREATE POLICY role_requirements_read ON public.role_requirements FOR SELECT TO anon, authenticated USING (true);

-- ---- Holding defaults (ACADEMIX_PLAN Part VIII 3.2; the owner sets the real numbers) -------
-- Skill tests and hidden check items do not exist yet, so for now:
--   creator / translator: 50 correct answers at 70%+ accuracy stand in for the skill test;
--   reviewer: 50 approved pieces of content (the reviewer test and check-item agreement come later);
--   teacher: 20 approved pieces of content, then staff verify proof of teaching.
-- A rule whose kind the server does not know is never met, so a typo locks a role rather than
-- opening it.
INSERT INTO public.role_requirements (roles_id, role_requirements_route, role_requirements_rules)
SELECT rt.roles_id, v.route, v.rules::jsonb
FROM (VALUES
  ('Roles.student',              'RoleRoute.signup', '[]'),
  ('Roles.creator',              'RoleRoute.earn',   '[{"kind":"answers_completed","min":50},{"kind":"answer_accuracy_pct","min":70}]'),
  ('Roles.translator',           'RoleRoute.earn',   '[{"kind":"answers_completed","min":50},{"kind":"answer_accuracy_pct","min":70}]'),
  ('Roles.reviewer',             'RoleRoute.earn',   '[{"kind":"content_approved","min":50}]'),
  ('Roles.academix_creator',     'RoleRoute.invite', '[]'),
  ('Roles.academix_reviewer',    'RoleRoute.invite', '[]'),
  ('Roles.teacher',              'RoleRoute.verify', '[{"kind":"content_approved","min":20}]'),
  ('Roles.parent',               'RoleRoute.verify', '[]'),
  ('Roles.academic_institution', 'RoleRoute.verify', '[]'),
  ('Roles.organization',         'RoleRoute.verify', '[]'),
  ('Roles.celebrity',            'RoleRoute.verify', '[]')
) AS v(checker, route, rules)
JOIN public.roles_table rt ON rt.roles_checker = v.checker;

-- ---- Internal helpers (no client access) ------------------------------------------------
-- The caller's progress. Authorship, review and approval are read exactly as get_role_dashboard
-- reads them (the uuid as a value in *_created_by / *_reviewed_by; approval = the first
-- Approval.* value), so the dashboard and the ladder never disagree.
CREATE FUNCTION public.role_metrics(p_user_id uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $f$
  WITH answers AS (
    SELECT count(*) FILTER (WHERE q.question_tracker_question_status = 'Question.completed') AS completed,
           count(*) FILTER (WHERE q.question_tracker_question_status = 'Question.failed')    AS failed
    FROM question_tracker_table q WHERE q.users_id = p_user_id
  ), content AS (
    SELECT t.approval_status AS approval,
           EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_created_by) je WHERE je.value = p_user_id::text) AS mine,
           EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_reviewed_by) je WHERE je.value = p_user_id::text) AS reviewed
      FROM topic_category_table t
    UNION ALL
    SELECT t.approval_status,
           EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) je WHERE je.value = p_user_id::text),
           EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_reviewed_by) je WHERE je.value = p_user_id::text)
      FROM topics_table t
    UNION ALL
    SELECT t.approval_status,
           EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_created_by) je WHERE je.value = p_user_id::text),
           EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_reviewed_by) je WHERE je.value = p_user_id::text)
      FROM questions_table t
  ), counted AS (
    SELECT count(*) FILTER (WHERE mine AND (SELECT je.value FROM jsonb_each_text(approval) je LIMIT 1) = 'Approval.approved') AS approved,
           count(*) FILTER (WHERE reviewed) AS reviewed
    FROM content
  )
  SELECT jsonb_build_object(
    'answers_completed',   a.completed,
    'answers_failed',      a.failed,
    'answer_accuracy_pct', CASE WHEN a.completed + a.failed = 0 THEN 0
                                ELSE floor(100.0 * a.completed / (a.completed + a.failed)) END,
    'content_approved',    c.approved,
    'content_reviewed',    c.reviewed)
  FROM answers a, counted c
$f$;

-- Each rule with its target, the person's current value, and whether it is met.
CREATE FUNCTION public.role_rules_status(p_rules jsonb, p_metrics jsonb) RETURNS jsonb
LANGUAGE sql IMMUTABLE SET search_path = public AS $f$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'kind',    e.r->>'kind',
           'target',  (e.r->>'min')::numeric,
           'current', COALESCE((p_metrics->>(e.r->>'kind'))::numeric, 0),
           'met',     COALESCE(p_metrics ? (e.r->>'kind')
                               AND (p_metrics->>(e.r->>'kind'))::numeric >= (e.r->>'min')::numeric, false)
         ) ORDER BY e.ord), '[]'::jsonb)
  FROM jsonb_array_elements(COALESCE(p_rules, '[]'::jsonb)) WITH ORDINALITY AS e(r, ord)
$f$;

CREATE FUNCTION public.role_rules_met(p_status jsonb) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $f$
  SELECT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_status) e WHERE NOT COALESCE((e->>'met')::boolean, false))
$f$;

CREATE FUNCTION public.is_academix_staff(p_user_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $f$
  SELECT EXISTS (SELECT 1 FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id
                 WHERE ut.users_id = p_user_id AND rt.roles_checker IN ('Roles.manager', 'Roles.administrator'))
$f$;

-- ---- The ladder, for anyone (landing page, instructions, sign-up) --------------------------
CREATE FUNCTION public.fetch_role_ladder_public(p_locale text DEFAULT 'en') RETURNS jsonb
LANGUAGE sql STABLE SET search_path = public AS $f$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'roles_id',       rt.roles_id,
           'roles_checker',  rt.roles_checker,
           'roles_level',    rt.roles_level,
           'roles_identity', (SELECT translation FROM translate(rt.roles_identity, p_locale)),
           'roles_perks',    COALESCE(rt.roles_perks->p_locale, rt.roles_perks->'en', '[]'::jsonb),
           'role_route',     rq.role_requirements_route,
           'role_rules',     rq.role_requirements_rules
         ) ORDER BY rt.roles_level), '[]'::jsonb)
  FROM roles_table rt
  JOIN role_requirements rq ON rq.roles_id = rt.roles_id
  WHERE rt.roles_is_public
$f$;

-- ---- The caller's own ladder ------------------------------------------------------------
CREATE FUNCTION public.get_role_ladder(p_locale text DEFAULT 'en') RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $f$
DECLARE
  v_uid     uuid;
  v_current uuid;
  v_active  boolean;
  v_metrics jsonb;
  v_pending jsonb;
BEGIN
  -- [gate] identity from the JWT, never a parameter (ACADEMIX_PLAN Part II 2.5).
  SELECT g.users_id INTO v_uid FROM public.gate_check(NULL, p_locale) g;
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING errcode = '28000';
  END IF;
  SELECT ut.roles_id INTO v_current FROM users_table ut WHERE ut.users_id = v_uid;
  IF v_current IS NULL THEN
    RAISE EXCEPTION 'not_authorized: no profile' USING errcode = '42501';
  END IF;

  v_active  := public.fetch_user_activation_status(v_uid);
  v_metrics := public.role_metrics(v_uid);
  SELECT jsonb_build_object('role_requests_id', q.role_requests_id, 'roles_id', q.roles_id,
                            'role_requests_created_at', q.role_requests_created_at)
    INTO v_pending
    FROM role_requests q WHERE q.users_id = v_uid AND q.role_requests_status = 'RoleRequest.pending';

  RETURN jsonb_build_object(
    'current_roles_id', v_current,
    'current_role_active', v_active,
    'metrics',          v_metrics,
    'pending_request',  v_pending,
    'roles', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'roles_id',        rt.roles_id,
               'roles_checker',   rt.roles_checker,
               'roles_level',     rt.roles_level,
               'roles_identity',  (SELECT translation FROM translate(rt.roles_identity, p_locale)),
               'roles_perks',     COALESCE(rt.roles_perks->p_locale, rt.roles_perks->'en', '[]'::jsonb),
               'role_route',      rq.role_requirements_route,
               'role_rules',      s.rules,
               'role_is_current', rt.roles_id = v_current,
               'role_eligible',   rq.role_requirements_route IN ('RoleRoute.earn', 'RoleRoute.verify')
                                  AND (rt.roles_id <> v_current OR NOT v_active)
                                  AND public.role_rules_met(s.rules)
                                  AND NOT (rq.role_requirements_route = 'RoleRoute.verify' AND v_pending IS NOT NULL)
             ) ORDER BY rt.roles_level), '[]'::jsonb)
      FROM roles_table rt
      JOIN role_requirements rq ON rq.roles_id = rt.roles_id
      CROSS JOIN LATERAL (SELECT public.role_rules_status(rq.role_requirements_rules, v_metrics) AS rules) s
      WHERE rt.roles_is_public)
  );
END
$f$;

-- ---- Claim a role --------------------------------------------------------------------------
-- earn: checked here and granted at once. verify: checked here, then queued for staff.
-- signup / invite: not claimable. Returns {status: RoleClaim.*}; never trusts a client value.
CREATE FUNCTION public.claim_role(p_roles_id uuid, p_note text DEFAULT NULL, p_locale text DEFAULT 'en') RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $f$
DECLARE
  v_uid       uuid;
  v_from      uuid;
  v_route     text;
  v_rules     jsonb;
  v_access    jsonb;
  v_metrics   jsonb;
  v_status    jsonb;
  v_pending   uuid;
  v_request   uuid;
BEGIN
  SELECT g.users_id INTO v_uid FROM public.gate_check(NULL, p_locale) g;
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING errcode = '28000';
  END IF;

  -- Serialise claims per person.
  SELECT ut.roles_id INTO v_from FROM users_table ut WHERE ut.users_id = v_uid FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized: no profile' USING errcode = '42501';
  END IF;

  SELECT rq.role_requirements_route, rq.role_requirements_rules, rt.roles_access
    INTO v_route, v_rules, v_access
    FROM roles_table rt JOIN role_requirements rq ON rq.roles_id = rt.roles_id
   WHERE rt.roles_id = p_roles_id AND rt.roles_is_public;
  IF NOT FOUND OR v_route NOT IN ('RoleRoute.earn', 'RoleRoute.verify') THEN
    RETURN jsonb_build_object('status', 'RoleClaim.unavailable');
  END IF;
  -- Holding a role is not enough: an account that chose a paid role before earned roles, and
  -- never paid, holds it without it being active. It may earn it like anyone else.
  IF v_from = p_roles_id AND public.fetch_user_activation_status(v_uid) THEN
    RETURN jsonb_build_object('status', 'RoleClaim.current');
  END IF;

  v_metrics := public.role_metrics(v_uid);
  v_status  := public.role_rules_status(v_rules, v_metrics);
  IF NOT public.role_rules_met(v_status) THEN
    RETURN jsonb_build_object('status', 'RoleClaim.not_eligible', 'role_rules', v_status);
  END IF;

  IF v_route = 'RoleRoute.earn' THEN
    UPDATE users_table
       SET roles_id = p_roles_id, users_roles_access = v_access, users_updated_at = now()
     WHERE users_id = v_uid;
    INSERT INTO role_grants (users_id, roles_id_from, roles_id_to, role_grants_reason, role_grants_evidence)
    VALUES (v_uid, v_from, p_roles_id, 'RoleGrant.earned', jsonb_build_object('metrics', v_metrics, 'rules', v_status));
    RETURN jsonb_build_object('status', 'RoleClaim.granted', 'roles_id', p_roles_id);
  END IF;

  SELECT q.role_requests_id INTO v_pending
    FROM role_requests q WHERE q.users_id = v_uid AND q.role_requests_status = 'RoleRequest.pending';
  IF v_pending IS NOT NULL THEN
    RETURN jsonb_build_object('status', 'RoleClaim.pending', 'role_requests_id', v_pending);
  END IF;
  INSERT INTO role_requests (users_id, roles_id, role_requests_note, role_requests_evidence)
  VALUES (v_uid, p_roles_id, left(p_note, 1000), jsonb_build_object('metrics', v_metrics, 'rules', v_status))
  RETURNING role_requests_id INTO v_request;
  RETURN jsonb_build_object('status', 'RoleClaim.requested', 'role_requests_id', v_request);
END
$f$;

-- ---- Staff --------------------------------------------------------------------------------
CREATE FUNCTION public.decide_role_request(p_role_requests_id uuid, p_approve boolean, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $f$
DECLARE
  v_staff  uuid := auth.uid();
  v_req    role_requests%ROWTYPE;
  v_from   uuid;
  v_access jsonb;
  v_route  text;
BEGIN
  IF v_staff IS NULL OR NOT public.is_academix_staff(v_staff) THEN
    RAISE EXCEPTION 'not_authorized: staff only' USING errcode = '42501';
  END IF;
  SELECT * INTO v_req FROM role_requests WHERE role_requests_id = p_role_requests_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'RoleDecision.not_found');
  END IF;
  IF v_req.role_requests_status <> 'RoleRequest.pending' THEN
    RETURN jsonb_build_object('status', 'RoleDecision.already_decided');
  END IF;
  IF v_req.users_id = v_staff THEN
    RAISE EXCEPTION 'not_authorized: staff cannot decide their own request' USING errcode = '42501';
  END IF;

  IF NOT p_approve THEN
    UPDATE role_requests
       SET role_requests_status = 'RoleRequest.rejected', role_requests_decided_by = v_staff,
           role_requests_decided_at = now(), role_requests_decision_note = left(p_note, 1000)
     WHERE role_requests_id = p_role_requests_id;
    RETURN jsonb_build_object('status', 'RoleDecision.rejected');
  END IF;

  SELECT rq.role_requirements_route, rt.roles_access INTO v_route, v_access
    FROM roles_table rt JOIN role_requirements rq ON rq.roles_id = rt.roles_id
   WHERE rt.roles_id = v_req.roles_id AND rt.roles_is_public;
  IF v_route IS DISTINCT FROM 'RoleRoute.verify' THEN
    RETURN jsonb_build_object('status', 'RoleDecision.role_unavailable');
  END IF;

  SELECT ut.roles_id INTO v_from FROM users_table ut WHERE ut.users_id = v_req.users_id FOR UPDATE;
  UPDATE users_table
     SET roles_id = v_req.roles_id, users_roles_access = v_access, users_updated_at = now()
   WHERE users_id = v_req.users_id;
  INSERT INTO role_grants (users_id, roles_id_from, roles_id_to, role_grants_reason, role_grants_evidence, role_grants_by, role_grants_note)
  VALUES (v_req.users_id, v_from, v_req.roles_id, 'RoleGrant.verified',
          jsonb_build_object('role_requests_id', v_req.role_requests_id, 'request_evidence', v_req.role_requests_evidence),
          v_staff, left(p_note, 1000));
  UPDATE role_requests
     SET role_requests_status = 'RoleRequest.approved', role_requests_decided_by = v_staff,
         role_requests_decided_at = now(), role_requests_decision_note = left(p_note, 1000)
   WHERE role_requests_id = p_role_requests_id;
  RETURN jsonb_build_object('status', 'RoleDecision.approved');
END
$f$;

-- Invite-only roles (academix_creator, academix_reviewer).
CREATE FUNCTION public.staff_grant_role(p_users_id uuid, p_roles_id uuid, p_note text DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $f$
DECLARE
  v_staff  uuid := auth.uid();
  v_from   uuid;
  v_access jsonb;
  v_route  text;
BEGIN
  IF v_staff IS NULL OR NOT public.is_academix_staff(v_staff) THEN
    RAISE EXCEPTION 'not_authorized: staff only' USING errcode = '42501';
  END IF;
  IF p_users_id = v_staff THEN
    RAISE EXCEPTION 'not_authorized: staff cannot grant themselves a role' USING errcode = '42501';
  END IF;
  SELECT rq.role_requirements_route, rt.roles_access INTO v_route, v_access
    FROM roles_table rt JOIN role_requirements rq ON rq.roles_id = rt.roles_id
   WHERE rt.roles_id = p_roles_id AND rt.roles_is_public;
  IF v_route IS DISTINCT FROM 'RoleRoute.invite' THEN
    RETURN jsonb_build_object('status', 'RoleInvite.not_invite_only');
  END IF;
  SELECT ut.roles_id INTO v_from FROM users_table ut WHERE ut.users_id = p_users_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'RoleInvite.user_not_found');
  END IF;
  IF v_from = p_roles_id THEN
    RETURN jsonb_build_object('status', 'RoleInvite.current');
  END IF;
  UPDATE users_table
     SET roles_id = p_roles_id, users_roles_access = v_access, users_updated_at = now()
   WHERE users_id = p_users_id;
  INSERT INTO role_grants (users_id, roles_id_from, roles_id_to, role_grants_reason, role_grants_by, role_grants_note)
  VALUES (p_users_id, v_from, p_roles_id, 'RoleGrant.invited', v_staff, left(p_note, 1000));
  RETURN jsonb_build_object('status', 'RoleInvite.granted');
END
$f$;

-- ---- Replaced functions (CREATE OR REPLACE keeps their owners and grants) --------------------
-- fetch_roles: only the sign-up roles. Same signature and shape, so old builds keep working and
-- simply offer student only. The full ladder is fetch_role_ladder_public / get_role_ladder.
CREATE OR REPLACE FUNCTION public.fetch_roles(p_locale text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
AS $function$
BEGIN
  -- Earned roles (ACADEMIX_PLAN Part VIII 3): every account starts at a sign-up role. Higher roles
  -- are earned or verified later through get_role_ladder / claim_role, never bought at sign-up.
  RETURN QUERY
  SELECT jsonb_build_object(
    'roles_id',         rt.roles_id,
    'roles_checker',    rt.roles_checker,
    'roles_level',      rt.roles_level,
    'roles_created_at', rt.roles_created_at,
    'roles_buy_in',     0,
    'roles_identity',   (SELECT translation FROM translate(rt.roles_identity, p_locale)),
    'roles_perks',      COALESCE(
                          rt.roles_perks->p_locale,
                          rt.roles_perks->'en',
                          '[]'::JSONB
                        )
  )
  FROM roles_table rt
  JOIN role_requirements rq ON rq.roles_id = rt.roles_id
  WHERE rt.roles_is_public = TRUE
    AND rq.role_requirements_route = 'RoleRoute.signup'
  ORDER BY rt.roles_level DESC;
END;
$function$;

-- Live sets search_path on these two outside their definitions (01_precheck section 1), and
-- CREATE OR REPLACE clears it, so it is set again right after each replacement.
ALTER FUNCTION public.fetch_roles(text) SET search_path = public, extensions, personal;

-- check_role_verification: unchanged, except that at sign-up (called with p_roles_id) a role that
-- is not a sign-up role is refused, so a crafted request cannot create a creator/teacher account.
CREATE OR REPLACE FUNCTION public.check_role_verification(p_users_id uuid DEFAULT NULL::uuid, p_roles_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
  v_roles_id      uuid;
  v_roles_level   int;
  v_roles_checker text;
  v_roles_access  jsonb;
  v_verification  boolean;
BEGIN
  IF p_users_id IS NULL AND p_roles_id IS NULL THEN
    RETURN jsonb_build_object(
      'status', 'RolesVerification.failed',
      'error',  'Missing fields',
      'data',   NULL
    );
  END IF;

  IF p_users_id IS NOT NULL THEN
    SELECT rt.roles_id, rt.roles_level, rt.roles_checker, rt.roles_access
    INTO   v_roles_id, v_roles_level, v_roles_checker, v_roles_access
    FROM   public.users_table ut
    JOIN   public.roles_table rt ON rt.roles_id = ut.roles_id
    WHERE  ut.users_id = p_users_id;
  ELSE
    SELECT roles_id, roles_level, roles_checker, roles_access
    INTO   v_roles_id, v_roles_level, v_roles_checker, v_roles_access
    FROM   public.roles_table
    WHERE  roles_id = p_roles_id;

    -- Earned roles: sign-up may only choose a sign-up role.
    IF v_roles_id IS NOT NULL AND NOT EXISTS (
         SELECT 1 FROM public.role_requirements rq
          WHERE rq.roles_id = v_roles_id AND rq.role_requirements_route = 'RoleRoute.signup') THEN
      RETURN jsonb_build_object(
        'status', 'RolesVerification.failed',
        'error',  'This role is earned after sign-up',
        'data',   NULL
      );
    END IF;
  END IF;

  IF v_roles_id IS NULL THEN
    RETURN jsonb_build_object(
      'status', 'RolesVerification.error',
      'error',  'Not found',
      'data',   NULL
    );
  END IF;

  v_verification := (v_roles_checker = 'Roles.student' AND v_roles_level = 1);

  RETURN jsonb_build_object(
    'status', 'RolesVerification.success',
    'error',  NULL,
    'data',   jsonb_build_object(
      'verification',  v_verification,
      'roles_id',      v_roles_id,
      'roles_checker', v_roles_checker,
      'roles_level',   v_roles_level,
      'roles_access',  v_roles_access   -- full map for Lambda to store
    )
  );
END;
$function$;
ALTER FUNCTION public.check_role_verification(uuid, uuid) SET search_path = public, extensions, personal;

-- fetch_user_activation_status: a role held through a grant is active. The student rule and the
-- legacy buy-in rule are exactly as before, so no existing account changes state.
CREATE OR REPLACE FUNCTION public.fetch_user_activation_status(p_user_id uuid DEFAULT NULL)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_result  BOOLEAN;
    -- Trusted: a request carrying a service_role JWT (the content Lambdas' assert_can_contribute
    -- path, which passes an already-verified id), or a direct database session with NO JWT claims
    -- as an admin role (SQL editor, migrations). PostgREST sets request.jwt.claims on every request,
    -- anon included, so a client never matches the second branch. Stricter than the previous
    -- session_user-only check, as in the 2026-10-17 remediation (update_user_payment).
    v_trusted BOOLEAN := coalesce(auth.jwt()->>'role', '') = 'service_role'
                         OR (coalesce(current_setting('request.jwt.claims', true), '') = ''
                             AND session_user IN ('postgres', 'supabase_admin'));
BEGIN
    -- Browser callers may never name a user: p_user_id is overwritten with auth.uid().
    IF NOT v_trusted THEN
        p_user_id := auth.uid();
    END IF;

    SELECT
        -- Earned roles (ACADEMIX_PLAN Part VIII 3): the current role was granted (earned,
        -- verified or invited). role_grants is append-only, so this cannot be forged by an update.
        EXISTS (
            SELECT 1 FROM role_grants g
             WHERE g.users_id = ut.users_id AND g.roles_id_to = ut.roles_id
        )
        OR (
            -- Unchanged: active flag plus student, or a confirmed legacy buy-in.
            ut.users_active = TRUE
            AND
            (
                rt.roles_checker = 'Roles.student'
                OR (
                    rt.roles_checker <> 'Roles.student'
                    AND (tt.transaction_receiver_amount + 1) >= rt.roles_buy_in
                    AND tt.transaction_sender_status   = 'TransactionStatus.success'
                    AND tt.transaction_receiver_status = 'TransactionStatus.success'
                )
            )
        )

    INTO v_result
    FROM        users_table       ut
    LEFT JOIN   roles_table       rt ON rt.roles_id      = ut.roles_id
    LEFT JOIN   transaction_table tt ON tt.transaction_id = ut.transaction_id
                                    AND tt.transaction_type = 'TransactionType.buy_in'
    WHERE ut.users_id = p_user_id;

    RETURN COALESCE(v_result, FALSE);

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'fetch_user_activation_status error for user %: %', p_user_id, SQLERRM;
        RETURN FALSE;
END;
$function$;

-- ---- No new buy-ins ---------------------------------------------------------------------------
-- make_payment calls gate_check('Features.buy_in') before any money moves, so this stops new
-- buy-ins cleanly. The previous value is in _earned_roles_migration for 03_rollback.sql.
UPDATE public.features_table SET features_active = false WHERE features_checker = 'Features.buy_in';

-- ---- Execute grants -----------------------------------------------------------------------------
-- Supabase's default privileges hand new functions to anon and authenticated; take them back first.
REVOKE ALL ON FUNCTION public.role_metrics(uuid), public.role_rules_status(jsonb, jsonb),
  public.role_rules_met(jsonb), public.is_academix_staff(uuid), public.role_grants_append_only(),
  public.fetch_role_ladder_public(text), public.get_role_ladder(text), public.claim_role(uuid, text, text),
  public.decide_role_request(uuid, boolean, text), public.staff_grant_role(uuid, uuid, text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fetch_role_ladder_public(text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_role_ladder(text), public.claim_role(uuid, text, text),
  public.decide_role_request(uuid, boolean, text), public.staff_grant_role(uuid, uuid, text)
  TO authenticated, service_role;
-- fetch_role_ladder_public runs as the caller and reads roles_table, role_requirements and
-- translate(); it is granted nothing beyond what fetch_roles already needed.

-- ---- Post-assertions ---------------------------------------------------------------------------
DO $post$
BEGIN
  IF (SELECT count(*) FROM public.role_requirements WHERE role_requirements_route = 'RoleRoute.signup') <> 1 THEN
    RAISE EXCEPTION 'expected exactly one sign-up role';
  END IF;
  IF (SELECT proconfig FROM pg_proc WHERE oid = 'public.fetch_roles(text)'::regprocedure) IS DISTINCT FROM ARRAY['search_path=public, extensions, personal']
     OR (SELECT proconfig FROM pg_proc WHERE oid = 'public.check_role_verification(uuid,uuid)'::regprocedure) IS DISTINCT FROM ARRAY['search_path=public, extensions, personal'] THEN
    RAISE EXCEPTION 'search_path was not restored on fetch_roles / check_role_verification';
  END IF;
  IF EXISTS (SELECT 1 FROM public.features_table WHERE features_checker = 'Features.buy_in' AND features_active) THEN
    RAISE EXCEPTION 'Features.buy_in is still active';
  END IF;
  IF has_function_privilege('anon', 'public.claim_role(uuid,text,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.role_metrics(uuid)', 'EXECUTE')
     OR has_table_privilege('authenticated', 'public.role_grants', 'INSERT')
     OR has_table_privilege('authenticated', 'public.role_requests', 'SELECT') THEN
    RAISE EXCEPTION 'grants are wider than intended';
  END IF;
END
$post$;

COMMIT;
