-- Rollback for _share_02_quiz_about_you.sql. Removes the quiz-about-yourself tables (and every quiz,
-- attempt and answer in them) and the share_* functions. The S1 guest guard stays.
BEGIN;
DROP FUNCTION IF EXISTS public.share_review(text);
DROP FUNCTION IF EXISTS public.share_my_quizzes();
DROP FUNCTION IF EXISTS public.share_close_quiz(uuid);
DROP FUNCTION IF EXISTS public.share_leaderboard(text, integer);
DROP FUNCTION IF EXISTS public.share_answer(uuid, uuid);
DROP FUNCTION IF EXISTS public.share_start(text, text);
DROP FUNCTION IF EXISTS public.share_get_quiz(text);
DROP FUNCTION IF EXISTS public.share_create_quiz(text, jsonb, integer);
DROP FUNCTION IF EXISTS public._share_rank(public.share_attempt_table);
DROP FUNCTION IF EXISTS public._share_question_json(public.share_attempt_table);
DROP FUNCTION IF EXISTS public._share_new_code();
DROP TABLE IF EXISTS public.share_answer_table;
DROP TABLE IF EXISTS public.share_attempt_table;
DROP TABLE IF EXISTS public.share_option_table;
DROP TABLE IF EXISTS public.share_question_table;
DROP TABLE IF EXISTS public.share_quiz_table;
COMMIT;
NOTIFY pgrst, 'reload schema';
