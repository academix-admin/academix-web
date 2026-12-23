BEGIN;
DROP FUNCTION IF EXISTS public.bank_review_decide(uuid, text, text, jsonb, text, text);
DROP FUNCTION IF EXISTS public.bank_review_queue(uuid, integer);
DROP FUNCTION IF EXISTS public.bank_overview();
DROP TABLE IF EXISTS public.question_bank_draft_table;
DROP TABLE IF EXISTS public.question_bank_topic_table;
DROP FUNCTION IF EXISTS public._bank_draw_sample();
COMMIT;
