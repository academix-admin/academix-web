-- _names_01_games: game names people understand (owner, 28 Dec 2026: "change the challenge name to a better names"). Players read "A-3" and
-- "MINI". Now the name says the size: Clash (from 6 or 10 players), Arena (20), Legends (30); Marathon means 20 questions, not 10.
-- challenge_key keeps the old English name for our own use: the nightly game was found by that name, so renaming would have stopped it.
BEGIN;
SET LOCAL lock_timeout = '4s';
ALTER TABLE public.challenge_table ADD COLUMN IF NOT EXISTS challenge_key text;
UPDATE public.challenge_table SET challenge_key = challenge_identity->>'en' WHERE users_id IS NULL AND challenge_key IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS challenge_key_idx ON public.challenge_table (challenge_key) WHERE users_id IS NULL;

UPDATE public.challenge_table c SET challenge_identity = c.challenge_identity || jsonb_build_object('en', n.en, 'fr', n.fr)
  FROM (VALUES ('A-3', 'Flash Duel', 'Duel éclair'), ('A-5', 'Duel', 'Duel'), ('A-8', 'Grand Duel', 'Grand duel'),
               ('STARTER', 'Warm-up', 'Échauffement'), ('MINI', 'Clash', 'Clash'), ('EXTENDED', 'Clash Marathon', 'Marathon Clash'),
               ('STANDARD', 'Arena', 'Arène'), ('ADVANCED', 'Arena Marathon', 'Marathon Arène'),
               ('PRO', 'Legends', 'Légendes'), ('PREMIUM', 'Legends Marathon', 'Marathon des Légendes')) n(key, en, fr)
 WHERE c.challenge_key = n.key AND c.users_id IS NULL;

DO $do$
DECLARE d text := pg_get_functiondef('public.schedule_daily_game(date)'::regprocedure); a text := $a$challenge_identity->>'en' = coalesce(v_cfg->>'scheduled_game_challenge', 'MINI')$a$;
BEGIN
  IF position(a IN d) = 0 THEN RAISE EXCEPTION 'schedule_daily_game is not the one this was written for'; END IF;
  EXECUTE replace(d, a, $b$users_id IS NULL AND challenge_key = coalesce(v_cfg->>'scheduled_game_challenge', 'MINI')$b$);
END $do$;
COMMIT;
