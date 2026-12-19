-- Rollback of _e6_pin_lockdown.sql. Restores what was there before (as the 19 Dec mirror and the
-- direct-write lockdown migration left it). Only for an emergency: it reopens both holes.

BEGIN;

GRANT EXECUTE ON FUNCTION personal.verify_login_pin(text, uuid) TO anon, authenticated;

GRANT INSERT, UPDATE, DELETE, TRUNCATE ON personal.users_login_pin_table TO anon, authenticated;
CREATE POLICY "Enable insert for the authenticated original users only" ON personal.users_login_pin_table
  AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = users_id);
CREATE POLICY "Enable update for authenticated original users only" ON personal.users_login_pin_table
  FOR UPDATE TO authenticated
  USING ((SELECT auth.uid()) = users_id)
  WITH CHECK ((SELECT auth.uid()) = users_id);

COMMIT;
