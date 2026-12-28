-- _lock_04_games_to_visitors: somebody not signed in could read every public game's row, with what it took in and what Academix kept
-- (ACADEMIX_PLAN XII.7, 28 Dec 2026). They read games through our functions only. Signed-in screens still follow a game's own row for the live
-- seat count, so nothing changes for them; private rooms were already hidden (ax_private_rooms). Rollback: _lock_04_games_to_visitors.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
DROP POLICY IF EXISTS ax_visitors_rpc_only ON public.pools_table;
CREATE POLICY ax_visitors_rpc_only ON public.pools_table AS RESTRICTIVE FOR SELECT TO anon USING ((COALESCE(current_setting('request.path'::text, true), ''::text) ~~ '/rpc/%'::text));
COMMIT;
