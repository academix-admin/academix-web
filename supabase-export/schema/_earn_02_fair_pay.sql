-- _earn_02 (owner, 21 Dec 2026, from the growth simulation):
--   1. 1v1 question pay never takes more than 60% of the platform charge in a 10-question game.
--      300 and 500 (charge 50): 3.33/4 + 3.33/4 a question -> 1.5 + 1.5 (they paid out 66.6 and 80 against
--      50, a loss on every full game). 800 (charge 100): 5 + 5 -> 3 + 3 (it took the whole charge).
--      Multiplayer stays as it is (its pay is well inside its charge).
--   2. The inviter share: 5% -> 15% of the friend's part of the platform charge (still the platform's
--      own money; inside the 5-15% affiliate range).
-- Rollback: _earn_02_fair_pay.rollback.sql.
BEGIN;
UPDATE public.challenge_table SET challenge_creator_share = 1.5, challenge_reviewer_share = 1.5
 WHERE challenge_id IN ('fe959458-d7f5-4a04-8418-0c7a07538c51', '9abc8126-e2ef-42ee-a19c-2a95a599e938');
UPDATE public.challenge_table SET challenge_creator_share = 3, challenge_reviewer_share = 3
 WHERE challenge_id = 'e7ff7c0c-80bb-45da-9bd5-3c7fdc1320af';
CREATE OR REPLACE FUNCTION public._invite_rules()
 RETURNS jsonb
 LANGUAGE sql IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'share', 0.15,            -- of a friend's part of a paid pool's platform charge, for as long as they play (_earn_02: was 0.05)
    'first_quiz_each', 50,    -- play credit to the friend and to the inviter, after the friend's first paid quiz
    'deposit_rate', 0.10,     -- of the friend's first deposit, to the inviter as play credit...
    'deposit_cap', 300,       -- ...up to this
    'credit_days', 7)         -- play credit lasts this long
$function$;
COMMIT;
