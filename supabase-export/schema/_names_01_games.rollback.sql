-- Puts the old names and the nightly game's old way of finding its type back.
BEGIN;
DO $do$
DECLARE d text := pg_get_functiondef('public.schedule_daily_game(date)'::regprocedure);
BEGIN
  EXECUTE replace(d, $b$users_id IS NULL AND challenge_key = coalesce(v_cfg->>'scheduled_game_challenge', 'MINI')$b$, $a$challenge_identity->>'en' = coalesce(v_cfg->>'scheduled_game_challenge', 'MINI')$a$);
END $do$;
UPDATE public.challenge_table SET challenge_identity = challenge_identity || jsonb_build_object('en', challenge_key, 'fr', challenge_key) WHERE users_id IS NULL AND challenge_key IS NOT NULL;
DROP INDEX IF EXISTS public.challenge_key_idx;
ALTER TABLE public.challenge_table DROP COLUMN IF EXISTS challenge_key;
COMMIT;
