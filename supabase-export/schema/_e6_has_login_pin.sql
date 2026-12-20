-- E6 (ACADEMIX_PLAN 5.4): "does this account have a PIN?" answered by the server, and the PIN hash
-- no longer readable by the client.
--
-- 1. personal.users_login_pin_table lets an authenticated user SELECT their own row, pin_hash
--    included. A 6-digit PIN has a million values; with the bcrypt hash in hand, anyone holding a
--    session can guess offline, with no 5-tries lockout. No client reads the table (checked 19 Dec:
--    academix-web/src and academix-app/lib), and every server reader uses the service role.
-- 2. public.has_login_pin(): true when the caller (auth.uid(), never a passed id) has a PIN. The apps
--    use it to ask accounts with no PIN to set one (sign-ups from 28 Jul to 19 Dec got none).
--
-- Rollback: _e6_has_login_pin.rollback.sql.

-- ---------------------------------------------------------------- CHECK (read only)
SELECT grantee, privilege_type FROM information_schema.role_table_grants
 WHERE table_schema = 'personal' AND table_name = 'users_login_pin_table' AND grantee IN ('anon', 'authenticated');
SELECT policyname, cmd FROM pg_policies WHERE schemaname = 'personal' AND tablename = 'users_login_pin_table';

-- ---------------------------------------------------------------- APPLY
BEGIN;

REVOKE SELECT ON personal.users_login_pin_table FROM anon, authenticated;
DROP POLICY IF EXISTS "Enable select for authenticated original users only" ON personal.users_login_pin_table;

CREATE OR REPLACE FUNCTION public.has_login_pin()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM personal.users_login_pin_table
     WHERE users_id = (SELECT auth.uid()) AND pin_hash IS NOT NULL
  );
$function$;

REVOKE EXECUTE ON FUNCTION public.has_login_pin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_login_pin() TO authenticated, service_role;

COMMIT;
