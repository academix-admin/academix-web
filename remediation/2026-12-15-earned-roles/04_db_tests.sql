-- =====================================================================================
-- Database tests for 02_migration.sql (earned roles).
-- Run as postgres (SQL editor) or in PGlite (dryrun/). Everything runs in ONE transaction that is
-- ROLLED BACK at the end, so nothing it creates is kept.
--
-- Each call runs as the real client role (anon / authenticated / service_role) with the JWT
-- claims PostgREST would set, so grants, RLS and the in-function guards are all exercised.
-- Fixtures fill every required column of the real tables automatically (pg_temp.insert_min), so
-- the same file runs against the full schema, not only the stand-in.
-- =====================================================================================

BEGIN;

CREATE TEMP TABLE _results (n serial, outcome text, label text);
GRANT INSERT, SELECT ON _results TO PUBLIC;
GRANT USAGE ON SEQUENCE _results_n_seq TO PUBLIC;

-- Runs p_sql as p_role (with sub = p_sub when given) and returns its first value as text, or
-- 'ERR:<sqlstate>' if it raised.
CREATE FUNCTION pg_temp.run_as(p_role text, p_sub text, p_sql text) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN p_sub IS NULL THEN json_build_object('role', p_role)::text
         ELSE json_build_object('role', p_role, 'sub', p_sub)::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(p_sub, ''), true);
  PERFORM set_config('request.jwt.claim.role', p_role, true);
  EXECUTE format('SET LOCAL ROLE %I', p_role);
  BEGIN
    EXECUTE p_sql INTO v;
  EXCEPTION WHEN OTHERS THEN
    v := 'ERR:' || SQLSTATE;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.role', '', true);
  RETURN v;
END
$f$;

-- Runs p_sql as the current (admin) user; returns its first value or 'ERR:<sqlstate>'.
CREATE FUNCTION pg_temp.try_sql(p_sql text) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  EXECUTE p_sql INTO v;
  RETURN v;
EXCEPTION WHEN OTHERS THEN
  RETURN 'ERR:' || SQLSTATE;
END
$f$;

CREATE FUNCTION pg_temp.expect(p_label text, p_got text, p_want text) RETURNS void
LANGUAGE sql AS $f$
  INSERT INTO _results (outcome, label)
  VALUES (CASE WHEN p_got IS NOT DISTINCT FROM p_want THEN 'PASS' ELSE 'FAIL' END,
          p_label || ' [want ' || coalesce(p_want, 'NULL') || ', got ' || coalesce(p_got, 'NULL') || ']');
$f$;

-- Inserts one row, filling every NOT NULL column that has no default with a type-shaped value,
-- and taking the given values for the rest.
CREATE FUNCTION pg_temp.insert_min(p_table regclass, p_values jsonb) RETURNS void
LANGUAGE plpgsql AS $f$
DECLARE
  r     record;
  cols  text[] := '{}';
  vals  text[] := '{}';
BEGIN
  FOR r IN
    SELECT a.attname, format_type(a.atttypid, a.atttypmod) AS typ, a.attnotnull,
           (d.adbin IS NOT NULL OR a.attidentity <> '' OR a.attgenerated <> '') AS has_default
    FROM pg_attribute a
    LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
    WHERE a.attrelid = p_table AND a.attnum > 0 AND NOT a.attisdropped
  LOOP
    IF p_values ? r.attname THEN
      cols := cols || quote_ident(r.attname);
      vals := vals || format('%L::%s', p_values->>r.attname, r.typ);
    ELSIF r.attnotnull AND NOT r.has_default THEN
      cols := cols || quote_ident(r.attname);
      vals := vals || CASE
        WHEN r.typ = 'uuid' THEN 'gen_random_uuid()'
        WHEN r.typ IN ('jsonb', 'json') THEN format('%L::%s', '{}', r.typ)
        WHEN r.typ IN ('integer', 'bigint', 'smallint', 'numeric', 'real', 'double precision') OR r.typ LIKE 'numeric(%' THEN '0'
        WHEN r.typ = 'boolean' THEN 'false'
        WHEN r.typ LIKE 'timestamp%' THEN 'now()'
        WHEN r.typ LIKE '%[]' THEN format('%L::%s', '{}', r.typ)
        ELSE quote_literal('earned-roles-test') END;
    END IF;
  END LOOP;
  EXECUTE format('INSERT INTO %s (%s) VALUES (%s)', p_table, array_to_string(cols, ', '), array_to_string(vals, ', '));
END
$f$;

-- ---- Fixtures (foreign-key checks off only while inserting them) ----------------------------
SET LOCAL session_replication_role = replica;
DO $fx$
DECLARE
  r_student  uuid := (SELECT roles_id FROM public.roles_table WHERE roles_checker = 'Roles.student');
  r_creator  uuid := (SELECT roles_id FROM public.roles_table WHERE roles_checker = 'Roles.creator');
  r_admin    uuid := (SELECT roles_id FROM public.roles_table WHERE roles_checker = 'Roles.administrator');
  v_tx       uuid := gen_random_uuid();
  -- Real foreign-key values: Postgres re-checks every foreign key of a row updated in the same
  -- transaction that inserted it, so made-up ids would fail when a test changes the role.
  v_country  uuid := coalesce((SELECT country_id FROM public.users_table LIMIT 1), gen_random_uuid());
  v_language uuid := coalesce((SELECT language_id FROM public.users_table LIMIT 1), gen_random_uuid());
  u          record;
  i          int;
BEGIN
  -- id suffix, role, users_active, correct answers, wrong answers, approved questions authored
  FOR u IN SELECT * FROM (VALUES
      ('e1', r_student, true,   5,  0,  0),   -- S1 a new student
      ('e2', r_student, true,  60, 10,  0),   -- S2 meets the creator rules (85%)
      ('e3', r_student, true,  60, 40,  0),   -- S3 enough answers, 60% accuracy
      ('e4', r_student, false,  0,  0,  0),   -- S4 a student whose account is not active
      ('e5', r_student, true,   0,  0, 25),   -- T1 25 approved questions: may request teacher
      ('e6', r_creator, false, 60,  5,  0),   -- U1 chose creator before earned roles, never paid
      ('e7', r_creator, true,   0,  0,  0),   -- L1 paid the legacy creator buy-in
      ('e9', r_admin,   true,   0,  0,  0)    -- STAFF
    ) AS t(sfx, role_id, active, good, bad, approved)
  LOOP
    -- On Supabase every profile points at a login (users_table.users_id -> auth.users.id).
    IF to_regclass('auth.users') IS NOT NULL THEN
      EXECUTE format('INSERT INTO auth.users (id, email, aud, role) VALUES (%L, %L, %L, %L)',
        '00000000-0000-4000-8000-0000000000' || u.sfx, 'earned-roles-' || u.sfx || '@test.invalid',
        'authenticated', 'authenticated');
    END IF;
    PERFORM pg_temp.insert_min('public.users_table', jsonb_build_object(
      'users_id', '00000000-0000-4000-8000-0000000000' || u.sfx,
      'users_username', 'earned_roles_' || u.sfx, 'users_names', 'Earned Roles ' || u.sfx,
      'users_email', 'earned-roles-' || u.sfx || '@test.invalid', 'users_dob', '1990-01-01',
      'users_sex', 'x', 'users_phone', '+000' || u.sfx, 'users_login_type', 'UserLoginType.email',
      'roles_id', u.role_id, 'users_active', u.active,
      'country_id', v_country, 'language_id', v_language));
    FOR i IN 1..u.good LOOP
      PERFORM pg_temp.insert_min('public.question_tracker_table', jsonb_build_object(
        'users_id', '00000000-0000-4000-8000-0000000000' || u.sfx, 'question_tracker_time_taken', 1,
        'question_tracker_question_status', 'Question.completed'));
    END LOOP;
    FOR i IN 1..u.bad LOOP
      PERFORM pg_temp.insert_min('public.question_tracker_table', jsonb_build_object(
        'users_id', '00000000-0000-4000-8000-0000000000' || u.sfx, 'question_tracker_time_taken', 1,
        'question_tracker_question_status', 'Question.failed'));
    END LOOP;
    FOR i IN 1..u.approved LOOP
      PERFORM pg_temp.insert_min('public.questions_table', jsonb_build_object(
        'questions_created_by', jsonb_build_object('en', '00000000-0000-4000-8000-0000000000' || u.sfx),
        'approval_status', '{"en":"Approval.approved"}'::jsonb));
    END LOOP;
  END LOOP;

  -- L1's confirmed legacy buy-in
  PERFORM pg_temp.insert_min('public.transaction_table', jsonb_build_object(
    'transaction_id', v_tx, 'transaction_type', 'TransactionType.buy_in', 'transaction_receiver_amount', 11000,
    'transaction_sender_status', 'TransactionStatus.success', 'transaction_receiver_status', 'TransactionStatus.success'));
  UPDATE public.users_table SET transaction_id = v_tx WHERE users_id = '00000000-0000-4000-8000-0000000000e7';
END
$fx$;
SET LOCAL session_replication_role = origin;

-- Short names
CREATE TEMP TABLE _ids AS SELECT
  '00000000-0000-4000-8000-0000000000e1'::text AS s1, '00000000-0000-4000-8000-0000000000e2'::text AS s2,
  '00000000-0000-4000-8000-0000000000e3'::text AS s3, '00000000-0000-4000-8000-0000000000e4'::text AS s4,
  '00000000-0000-4000-8000-0000000000e5'::text AS t1, '00000000-0000-4000-8000-0000000000e6'::text AS u1,
  '00000000-0000-4000-8000-0000000000e7'::text AS l1, '00000000-0000-4000-8000-0000000000e9'::text AS staff,
  (SELECT roles_id::text FROM public.roles_table WHERE roles_checker = 'Roles.student')          AS r_student,
  (SELECT roles_id::text FROM public.roles_table WHERE roles_checker = 'Roles.creator')          AS r_creator,
  (SELECT roles_id::text FROM public.roles_table WHERE roles_checker = 'Roles.teacher')          AS r_teacher,
  (SELECT roles_id::text FROM public.roles_table WHERE roles_checker = 'Roles.parent')           AS r_parent,
  (SELECT roles_id::text FROM public.roles_table WHERE roles_checker = 'Roles.academix_creator') AS r_axcreator,
  (SELECT roles_id::text FROM public.roles_table WHERE roles_checker = 'Roles.manager')          AS r_manager;
GRANT SELECT ON _ids TO PUBLIC;

-- Helper: one role's field from the caller's ladder.
CREATE FUNCTION pg_temp.ladder_sql(p_checker text, p_field text) RETURNS text LANGUAGE sql AS $f$
  SELECT format($q$SELECT r->>%L FROM jsonb_array_elements(public.get_role_ladder('en')->'roles') r WHERE r->>'roles_checker' = %L$q$, p_field, p_checker)
$f$;

DO $tests$
DECLARE
  i  _ids%ROWTYPE;
  v  text;
  rq text;
BEGIN
  SELECT * INTO i FROM _ids;

  -- ---- A. Who can reach what ----------------------------------------------------------------
  PERFORM pg_temp.expect('A1 anon cannot read their ladder',
    left(pg_temp.run_as('anon', NULL, $q$SELECT public.get_role_ladder('en')::text$q$), 9), 'ERR:42501');
  PERFORM pg_temp.expect('A2 anon cannot claim a role',
    left(pg_temp.run_as('anon', NULL, format($q$SELECT public.claim_role(%L)::text$q$, i.r_creator)), 9), 'ERR:42501');
  PERFORM pg_temp.expect('A3 anon can read the public ladder (11 public roles with a route)',
    pg_temp.run_as('anon', NULL, $q$SELECT jsonb_array_length(public.fetch_role_ladder_public('en'))::text$q$), '11');
  PERFORM pg_temp.expect('A4 sign-up (fetch_roles) offers student only',
    pg_temp.run_as('anon', NULL, $q$SELECT string_agg(r->>'roles_checker', ',') FROM public.fetch_roles('en') r$q$), 'Roles.student');
  PERFORM pg_temp.expect('A5 anon cannot read role_grants',
    pg_temp.run_as('anon', NULL, 'SELECT count(*)::text FROM public.role_grants'), 'ERR:42501');
  PERFORM pg_temp.expect('A6 a signed-in user cannot write role_grants directly',
    pg_temp.run_as('authenticated', i.s1, format($q$INSERT INTO public.role_grants (users_id, roles_id_to, role_grants_reason) VALUES (%L, %L, 'RoleGrant.earned') RETURNING 'x'$q$, i.s1, i.r_creator)), 'ERR:42501');
  PERFORM pg_temp.expect('A7 a signed-in user cannot read role_requests directly',
    pg_temp.run_as('authenticated', i.s1, 'SELECT count(*)::text FROM public.role_requests'), 'ERR:42501');
  PERFORM pg_temp.expect('A8 a signed-in user cannot read another person''s metrics',
    pg_temp.run_as('authenticated', i.s1, format($q$SELECT public.role_metrics(%L)::text$q$, i.s2)), 'ERR:42501');

  -- ---- B. Earning a role ----------------------------------------------------------------------
  PERFORM pg_temp.expect('B1 a new student is not eligible for creator',
    pg_temp.run_as('authenticated', i.s1, pg_temp.ladder_sql('Roles.creator', 'role_eligible')), 'false');
  PERFORM pg_temp.expect('B2 the ladder shows their progress (5 of 50 correct answers)',
    pg_temp.run_as('authenticated', i.s1, $q$SELECT (r->'role_rules'->0->>'current') || '/' || (r->'role_rules'->0->>'target') FROM jsonb_array_elements(public.get_role_ladder('en')->'roles') r WHERE r->>'roles_checker' = 'Roles.creator'$q$), '5/50');
  PERFORM pg_temp.expect('B3 claiming creator too early is refused',
    pg_temp.run_as('authenticated', i.s1, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_creator)), 'RoleClaim.not_eligible');
  PERFORM pg_temp.expect('B4 60% accuracy is not enough',
    pg_temp.run_as('authenticated', i.s3, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_creator)), 'RoleClaim.not_eligible');
  PERFORM pg_temp.expect('B5 a student who meets the rules is eligible',
    pg_temp.run_as('authenticated', i.s2, pg_temp.ladder_sql('Roles.creator', 'role_eligible')), 'true');
  PERFORM pg_temp.expect('B6 ... and is granted creator',
    pg_temp.run_as('authenticated', i.s2, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_creator)), 'RoleClaim.granted');
  PERFORM pg_temp.expect('B7 users_table now holds creator',
    (SELECT roles_id::text FROM public.users_table WHERE users_id = i.s2::uuid), i.r_creator);
  PERFORM pg_temp.expect('B8 the earned role counts as active',
    pg_temp.run_as('authenticated', i.s2, 'SELECT public.fetch_user_activation_status()::text'), 'true');
  PERFORM pg_temp.expect('B9 one grant recorded, earned, from student',
    (SELECT count(*)::text FROM public.role_grants WHERE users_id = i.s2::uuid AND role_grants_reason = 'RoleGrant.earned' AND roles_id_from = i.r_student::uuid), '1');
  PERFORM pg_temp.expect('B10 claiming the same role again says current',
    pg_temp.run_as('authenticated', i.s2, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_creator)), 'RoleClaim.current');
  PERFORM pg_temp.expect('B11 an invite-only role cannot be claimed',
    pg_temp.run_as('authenticated', i.s2, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_axcreator)), 'RoleClaim.unavailable');
  PERFORM pg_temp.expect('B12 an internal role cannot be claimed',
    pg_temp.run_as('authenticated', i.s2, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_manager)), 'RoleClaim.unavailable');
  PERFORM pg_temp.expect('B13 the sign-up role cannot be claimed',
    pg_temp.run_as('authenticated', i.s2, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_student)), 'RoleClaim.unavailable');

  -- ---- C. Verified roles ---------------------------------------------------------------------
  PERFORM pg_temp.expect('C1 teacher without approved content is refused',
    pg_temp.run_as('authenticated', i.s2, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_teacher)), 'RoleClaim.not_eligible');
  PERFORM pg_temp.expect('C2 teacher with 25 approved questions is queued for staff',
    pg_temp.run_as('authenticated', i.t1, format($q$SELECT public.claim_role(%L, 'TRCN registration attached')->>'status'$q$, i.r_teacher)), 'RoleClaim.requested');
  PERFORM pg_temp.expect('C3 asking again says pending',
    pg_temp.run_as('authenticated', i.t1, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_teacher)), 'RoleClaim.pending');
  PERFORM pg_temp.expect('C4 one open request at a time',
    pg_temp.run_as('authenticated', i.t1, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_parent)), 'RoleClaim.pending');
  PERFORM pg_temp.expect('C5 the role does not change until staff decide',
    (SELECT roles_id::text FROM public.users_table WHERE users_id = i.t1::uuid), i.r_student);
  SELECT role_requests_id::text INTO rq FROM public.role_requests WHERE users_id = i.t1::uuid;
  PERFORM pg_temp.expect('C6 a member cannot decide their own request',
    pg_temp.run_as('authenticated', i.t1, format($q$SELECT public.decide_role_request(%L, true)::text$q$, rq)), 'ERR:42501');
  PERFORM pg_temp.expect('C7 a creator cannot decide requests',
    pg_temp.run_as('authenticated', i.s2, format($q$SELECT public.decide_role_request(%L, true)::text$q$, rq)), 'ERR:42501');
  PERFORM pg_temp.expect('C8 staff approve',
    pg_temp.run_as('authenticated', i.staff, format($q$SELECT public.decide_role_request(%L, true, 'TRCN checked')->>'status'$q$, rq)), 'RoleDecision.approved');
  PERFORM pg_temp.expect('C9 the member is now a teacher',
    (SELECT roles_id::text FROM public.users_table WHERE users_id = i.t1::uuid), i.r_teacher);
  PERFORM pg_temp.expect('C10 the grant records who verified it',
    (SELECT count(*)::text FROM public.role_grants WHERE users_id = i.t1::uuid AND role_grants_reason = 'RoleGrant.verified' AND role_grants_by = i.staff::uuid), '1');
  PERFORM pg_temp.expect('C11 the teacher role is active',
    pg_temp.run_as('authenticated', i.t1, 'SELECT public.fetch_user_activation_status()::text'), 'true');
  PERFORM pg_temp.expect('C12 a decided request cannot be decided again',
    pg_temp.run_as('authenticated', i.staff, format($q$SELECT public.decide_role_request(%L, false)->>'status'$q$, rq)), 'RoleDecision.already_decided');
  PERFORM pg_temp.expect('C13 staff can invite to an invite-only role',
    pg_temp.run_as('authenticated', i.staff, format($q$SELECT public.staff_grant_role(%L, %L)->>'status'$q$, i.s2, i.r_axcreator)), 'RoleInvite.granted');
  PERFORM pg_temp.expect('C14 staff cannot use the invite path for a verified role',
    pg_temp.run_as('authenticated', i.staff, format($q$SELECT public.staff_grant_role(%L, %L)->>'status'$q$, i.s3, i.r_teacher)), 'RoleInvite.not_invite_only');
  PERFORM pg_temp.expect('C15 a creator cannot invite',
    pg_temp.run_as('authenticated', i.s2, format($q$SELECT public.staff_grant_role(%L, %L)::text$q$, i.s3, i.r_axcreator)), 'ERR:42501');

  -- ---- D. Integrity --------------------------------------------------------------------------
  PERFORM pg_temp.expect('D1 role_grants cannot be updated, even by the owner',
    pg_temp.try_sql($q$UPDATE public.role_grants SET role_grants_reason = 'RoleGrant.invited' RETURNING 'x'$q$), 'ERR:42501');
  PERFORM pg_temp.expect('D2 role_grants cannot be deleted, even by the owner',
    pg_temp.try_sql($q$DELETE FROM public.role_grants RETURNING 'x'$q$), 'ERR:42501');
  PERFORM pg_temp.expect('D3 sign-up as creator is refused',
    pg_temp.try_sql(format($q$SELECT public.check_role_verification(NULL, %L)->>'status'$q$, i.r_creator)), 'RolesVerification.failed');
  PERFORM pg_temp.expect('D4 sign-up as student still works',
    pg_temp.try_sql(format($q$SELECT public.check_role_verification(NULL, %L)->>'status'$q$, i.r_student)), 'RolesVerification.success');
  PERFORM pg_temp.expect('D5 new buy-ins are switched off',
    (SELECT features_active::text FROM public.features_table WHERE features_checker = 'Features.buy_in'), 'false');

  -- ---- E. Existing accounts keep their state ---------------------------------------------------
  PERFORM pg_temp.expect('E1 a paid legacy creator stays active',
    pg_temp.run_as('authenticated', i.l1, 'SELECT public.fetch_user_activation_status()::text'), 'true');
  PERFORM pg_temp.expect('E2 an active student stays active',
    pg_temp.run_as('authenticated', i.s1, 'SELECT public.fetch_user_activation_status()::text'), 'true');
  PERFORM pg_temp.expect('E3 an inactive student stays inactive',
    pg_temp.run_as('authenticated', i.s4, 'SELECT public.fetch_user_activation_status()::text'), 'false');
  PERFORM pg_temp.expect('E4 an unpaid legacy creator is not active',
    pg_temp.run_as('authenticated', i.u1, 'SELECT public.fetch_user_activation_status()::text'), 'false');
  PERFORM pg_temp.expect('E5 ... can earn the role they hold',
    pg_temp.run_as('authenticated', i.u1, format($q$SELECT public.claim_role(%L)->>'status'$q$, i.r_creator)), 'RoleClaim.granted');
  PERFORM pg_temp.expect('E6 ... and it is then active',
    pg_temp.run_as('authenticated', i.u1, 'SELECT public.fetch_user_activation_status()::text'), 'true');
  PERFORM pg_temp.expect('E7 the service path can still check any user (assert_can_contribute)',
    pg_temp.run_as('service_role', NULL, format($q$SELECT public.fetch_user_activation_status(%L)::text$q$, i.s2)), 'true');
END
$tests$;

-- ---- Report ----------------------------------------------------------------------------------
SELECT outcome, label FROM _results ORDER BY n;
SELECT CASE WHEN count(*) FILTER (WHERE outcome = 'FAIL') = 0
            THEN 'ALL ' || count(*) || ' PASSED'
            ELSE count(*) FILTER (WHERE outcome = 'FAIL') || ' FAILED of ' || count(*) END AS summary
FROM _results;

ROLLBACK;
