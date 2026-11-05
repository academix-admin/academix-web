-- =====================================================================================
-- Database-level tests for 02_migration.sql. TEST DATABASE ONLY (the local stack in TESTING.md).
-- Run as a superuser (local stack: supabase_admin). Everything runs in one transaction that is
-- ROLLED BACK at the end, so the test database is left as it was.
--
-- Each case switches to the real client role (anon / authenticated / service_role) with the JWT
-- claims PostgREST would set, so grants, RLS and the in-function guard are all exercised.
--
-- Plain SQL (no psql meta-commands), so it runs in psql, the SQL editor of a TEST project, or
-- PGlite. The top-up test through the real balance trigger is 04b_topup_test.sql (full schema only).
-- =====================================================================================

BEGIN;

CREATE TEMP TABLE _results (n serial, outcome text, label text);
GRANT INSERT, SELECT ON _results TO PUBLIC;
GRANT USAGE ON SEQUENCE _results_n_seq TO PUBLIC;

-- Runs p_sql as p_role with p_claims; records PASS if the outcome matches p_expect
-- ('denied' = SQLSTATE 42501, 'allowed' = no error). Returns the statement's first value, if any.
CREATE FUNCTION pg_temp.check_as(p_role text, p_claims jsonb, p_sql text, p_expect text, p_label text)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v_result text;
  v_outcome text;
BEGIN
  PERFORM set_config('request.jwt.claims', p_claims::text, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(p_claims->>'sub', ''), true);
  PERFORM set_config('request.jwt.claim.role', coalesce(p_claims->>'role', ''), true);
  -- PostgREST reports '/rpc/<fn>' for a function call and '/<table>' for direct table access.
  PERFORM set_config('request.path', CASE WHEN p_sql ~* '^[[:space:]]*select[[:space:]]+public[.][a-z_]+[(]' THEN '/rpc/call' ELSE '/table' END, true);
  EXECUTE format('SET LOCAL ROLE %I', p_role);
  BEGIN
    EXECUTE p_sql INTO v_result;
    v_outcome := 'allowed';
  EXCEPTION WHEN insufficient_privilege THEN
    v_outcome := 'denied';
  END;
  RESET ROLE;
  INSERT INTO _results (outcome, label)
  VALUES (CASE WHEN v_outcome = p_expect THEN 'PASS' ELSE 'FAIL' END,
          p_label || ' [expected ' || p_expect || ', got ' || v_outcome || ']');
  RETURN v_result;
END
$f$;

-- ---- Fixtures (FK checks off only while inserting them) ------------------------------
SET LOCAL session_replication_role = replica;
INSERT INTO public.users_table (users_id, users_username, users_names, users_email, users_dob, users_sex,
                                roles_id, country_id, language_id, users_phone, users_login_type)
VALUES ('00000000-0000-4000-8000-0000000000a1', 'c2c3_test_user', 'C2C3 Test', 'c2c3@test.invalid',
        '1990-01-01', 'x', gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), '+000', 'UserLoginType.email')
ON CONFLICT DO NOTHING;
INSERT INTO public.redirect_link_table (redirect_link_id, redirect_link_value) VALUES
  ('redirect', 'https://test.invalid/r'),
  ('c2c3_target', 'https://test.invalid/target')
ON CONFLICT DO NOTHING;
SET LOCAL session_replication_role = origin;

-- ---- A. C2: the redirect tables and functions ----------------------------------------
SELECT pg_temp.check_as('anon', '{"role":"anon"}',
  'SELECT count(*)::text FROM public.redirect_consume_table', 'denied', 'A1 anon cannot read redirect_consume_table');
SELECT pg_temp.check_as('anon', '{"role":"anon"}',
  'SELECT count(*)::text FROM public.redirect_link_table', 'denied', 'A2 anon cannot read redirect_link_table');
SELECT pg_temp.check_as('authenticated', '{"role":"authenticated","sub":"00000000-0000-4000-8000-0000000000a1"}',
  'SELECT count(*)::text FROM public.redirect_consume_table', 'denied', 'A3 signed-in user cannot read redirect_consume_table');
SELECT pg_temp.check_as('authenticated', '{"role":"authenticated","sub":"00000000-0000-4000-8000-0000000000a1"}',
  $q$INSERT INTO public.redirect_consume_table (users_id, redirect_link_id) VALUES ('00000000-0000-4000-8000-0000000000a1', 'c2c3_target') RETURNING 'x'$q$,
  'denied', 'A4 signed-in user cannot insert into redirect_consume_table directly');
SELECT pg_temp.check_as('anon', '{"role":"anon"}',
  $q$SELECT public.consume_redirect(gen_random_uuid())::text$q$, 'denied', 'A5 anon cannot call consume_redirect');
SELECT pg_temp.check_as('authenticated', '{"role":"authenticated","sub":"00000000-0000-4000-8000-0000000000a1"}',
  $q$SELECT public.consume_redirect(gen_random_uuid())::text$q$, 'denied', 'A6 signed-in user cannot call consume_redirect');
SELECT pg_temp.check_as('anon', '{"role":"anon"}',
  $q$SELECT public.create_redirect_consumer('c2c3_target')::text$q$, 'denied', 'A7 anon cannot call create_redirect_consumer');

-- The real flow must still work: the app creates a consumer, the web route (service role) consumes it.
DO $flow$
DECLARE
  v_created jsonb;
  v_id uuid;
  v_first jsonb;
  v_second jsonb;
BEGIN
  v_created := pg_temp.check_as('authenticated', '{"role":"authenticated","sub":"00000000-0000-4000-8000-0000000000a1"}',
    $q$SELECT public.create_redirect_consumer('c2c3_target')::text$q$, 'allowed', 'A8 signed-in user can create a redirect consumer')::jsonb;
  INSERT INTO _results (outcome, label) VALUES
    (CASE WHEN v_created->>'status' = 'Redirect.success' THEN 'PASS' ELSE 'FAIL' END,
     'A9 create_redirect_consumer returns Redirect.success [got ' || coalesce(v_created->>'status', 'null') || ']');
  v_id := split_part(v_created->>'redirectTo', '/', -1)::uuid;

  v_first := pg_temp.check_as('service_role', '{"role":"service_role"}',
    format('SELECT public.consume_redirect(%L)::text', v_id), 'allowed', 'A10 service role can consume')::jsonb;
  INSERT INTO _results (outcome, label) VALUES
    (CASE WHEN v_first->>'status' = 'Redirect.accept'
               AND v_first->>'userId' = '00000000-0000-4000-8000-0000000000a1' THEN 'PASS' ELSE 'FAIL' END,
     'A11 consume returns Redirect.accept for the right user [got ' || coalesce(v_first->>'status', 'null') || ']');

  v_second := pg_temp.check_as('service_role', '{"role":"service_role"}',
    format('SELECT public.consume_redirect(%L)::text', v_id), 'allowed', 'A12 second consume runs')::jsonb;
  INSERT INTO _results (outcome, label) VALUES
    (CASE WHEN v_second->>'status' = 'Redirect.reject' THEN 'PASS' ELSE 'FAIL' END,
     'A13 a consume id works once [got ' || coalesce(v_second->>'status', 'null') || ']');
END
$flow$;

SELECT pg_temp.check_as('anon', '{"role":"anon"}',
  $q$SELECT public.fetch_redirect_links(ARRAY['redirect'])->>'redirect'$q$, 'allowed', 'A14 anon can still fetch redirect links');

-- ---- C. C3: update_user_payment refuses every client role ----------------------------
SELECT pg_temp.check_as('anon', '{"role":"anon"}',
  $q$SELECT public.update_user_payment('PaymentEvent.charge', 1020, 'NGN', 'SUCCESSFUL', 'ADC-C2C3-TEST', '1', 'FLUTTERWAVE', 0)::text$q$,
  'denied', 'C1 anon cannot call update_user_payment');
SELECT pg_temp.check_as('authenticated', '{"role":"authenticated","sub":"00000000-0000-4000-8000-0000000000a1"}',
  $q$SELECT public.update_user_payment('PaymentEvent.charge', 1020, 'NGN', 'SUCCESSFUL', 'ADC-C2C3-TEST', '1', 'FLUTTERWAVE', 0)::text$q$,
  'denied', 'C2 signed-in user cannot call update_user_payment');

-- The guard holds on its own: grant EXECUTE back and make it SECURITY DEFINER (what a careless
-- Q35 conversion would do), then call as a signed-in user. It must still be refused.
DO $c3$
DECLARE
  v text;
BEGIN
  BEGIN
    ALTER FUNCTION public.update_user_payment(text,numeric,text,text,text,text,text,numeric) SECURITY DEFINER;
    GRANT EXECUTE ON FUNCTION public.update_user_payment(text,numeric,text,text,text,text,text,numeric) TO authenticated;
    PERFORM pg_temp.check_as('authenticated', '{"role":"authenticated","sub":"00000000-0000-4000-8000-0000000000a1"}',
      $q$SELECT public.update_user_payment('PaymentEvent.charge', 1020, 'NGN', 'SUCCESSFUL', 'ADC-C2C3-TEST', '1', 'FLUTTERWAVE', 0)::text$q$,
      'denied', 'C3 the internal guard refuses a signed-in user even as SECURITY DEFINER with EXECUTE granted');
    SELECT outcome || '|' || label INTO v FROM _results WHERE label LIKE 'C3 %';
    -- Undo the ALTER and GRANT by failing this inner block on purpose, carrying the result out.
    RAISE EXCEPTION USING errcode = 'P0001', message = v;
  EXCEPTION WHEN raise_exception THEN
    INSERT INTO _results (outcome, label) VALUES (split_part(SQLERRM, '|', 1), split_part(SQLERRM, '|', 2));
  END;
END
$c3$;


-- ---- Report --------------------------------------------------------------------------
SELECT outcome, label FROM _results ORDER BY n;
SELECT CASE WHEN count(*) FILTER (WHERE outcome = 'FAIL') = 0
            THEN 'ALL ' || count(*) || ' PASSED'
            ELSE count(*) FILTER (WHERE outcome = 'FAIL') || ' FAILED of ' || count(*) END AS summary
FROM _results;

ROLLBACK;
