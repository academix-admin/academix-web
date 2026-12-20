-- Rollback of _e6_has_login_pin.sql: the owner can read their PIN row again; has_login_pin removed.

BEGIN;

GRANT SELECT ON personal.users_login_pin_table TO anon, authenticated;
CREATE POLICY "Enable select for authenticated original users only" ON personal.users_login_pin_table
  AS PERMISSIVE FOR SELECT TO authenticated USING ((SELECT auth.uid()) = users_id);

DROP FUNCTION IF EXISTS public.has_login_pin();

COMMIT;
