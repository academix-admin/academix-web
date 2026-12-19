-- E6 (ACADEMIX_PLAN 5.4): the PIN is checked and written only by the server. PREPARED, NOT APPLIED.
--
-- Found 19 Dec while planning E6, from the read-only mirror in supabase-export (confirm live first,
-- with the CHECK queries below):
--   1. personal.verify_login_pin(pin, users_id) verifies nothing: `if true then` it returns
--      get_user_record(users_id) for ANY user id the caller passes. The app's login-PIN screen (shown
--      on reopening) calls it, so that screen accepts any PIN, and any signed-in caller can read
--      another user's record by id.
--   2. personal.users_login_pin_table still has INSERT and UPDATE policies for `authenticated` on the
--      caller's own row. With table grants, a signed-in user could write their own pin_hash or reset
--      failed_attempts / locked_until (the 5-tries lockout) straight through PostgREST. Every real
--      write goes through the PIN Lambdas (create/change/verify_academix_pin) with the service role.
--
-- Confirmed live 19 Dec with the CHECK queries: verify_login_pin is `if true` and executable by anon
-- and authenticated; anon and authenticated hold every table privilege (INSERT, UPDATE, DELETE,
-- TRUNCATE...). Direct REST writes are already refused by the RESTRICTIVE ax_rpc_only_* policies
-- (writes only inside /rpc/ calls), and get_user_record is SECURITY INVOKER, so what it returns is
-- still bounded by row security; the PIN check itself is what is missing. Applied 19 Dec (owner:
-- "Check + apply now"), before the app's E6 lock change.
--
-- Originally: apply AFTER the app no longer calls verify_login_pin (E6 item 2 moves reopening onto the idle
-- lock, which uses verify_academix_pin). Applied earlier, app builds that use the login-PIN screen
-- cannot get past it. Rollback: _e6_pin_lockdown.rollback.sql.

-- ---------------------------------------------------------------- CHECK (read only, run first)
SELECT pg_get_functiondef('personal.verify_login_pin(text,uuid)'::regprocedure);

SELECT grantee, privilege_type
  FROM information_schema.role_table_grants
 WHERE table_schema = 'personal' AND table_name = 'users_login_pin_table'
   AND grantee IN ('anon', 'authenticated')
 ORDER BY 1, 2;

SELECT policyname, cmd, roles FROM pg_policies
 WHERE schemaname = 'personal' AND tablename = 'users_login_pin_table';

SELECT r.rolname, has_function_privilege(r.rolname, 'personal.verify_login_pin(text,uuid)', 'EXECUTE')
  FROM pg_roles r WHERE r.rolname IN ('anon', 'authenticated');

-- ---------------------------------------------------------------- APPLY
BEGIN;

REVOKE EXECUTE ON FUNCTION personal.verify_login_pin(text, uuid) FROM PUBLIC, anon, authenticated;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON personal.users_login_pin_table FROM anon, authenticated;
DROP POLICY IF EXISTS "Enable insert for the authenticated original users only" ON personal.users_login_pin_table;
DROP POLICY IF EXISTS "Enable update for authenticated original users only" ON personal.users_login_pin_table;

COMMIT;

-- Re-run the CHECK queries: no INSERT/UPDATE/DELETE grants for anon/authenticated, only the SELECT
-- policy left, verify_login_pin not executable by anon/authenticated.
