-- Takes missions and medals away, with the stars people collected.
BEGIN;
DROP FUNCTION IF EXISTS public.goals_mine(text), public.goal_collect(text), public._goals_now(uuid), public._goal_facts(uuid, timestamptz);
DROP TABLE IF EXISTS public.goal_done_table, public.goal_table;
DROP INDEX IF EXISTS public.share_attempt_player_done_idx, public.users_referred_idx, public.hunt_find_user_idx;
COMMIT;
NOTIFY pgrst, 'reload schema';
