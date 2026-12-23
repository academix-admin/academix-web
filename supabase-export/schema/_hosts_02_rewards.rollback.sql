BEGIN;
DROP TRIGGER IF EXISTS share_reward_on_done ON public.share_attempt_table;
DROP TRIGGER IF EXISTS share_reward_on_claim ON public.share_attempt_table;
DROP TRIGGER IF EXISTS share_reward_on_close ON public.share_quiz_table;
DROP FUNCTION IF EXISTS public.share_reward_status(text);
DROP FUNCTION IF EXISTS public.share_reward_quote(numeric, integer);
DROP FUNCTION IF EXISTS public.share_reward_fund(uuid, text, numeric, integer, integer);
-- The helpers and tables stay: they record money taken and paid. Close open reward quizzes first, so their
-- unclaimed funds go back, before rolling back.
COMMIT;
