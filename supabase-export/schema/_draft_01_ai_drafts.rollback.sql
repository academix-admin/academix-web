BEGIN;
DROP FUNCTION IF EXISTS public.question_draft_log(uuid, uuid, int);
DROP FUNCTION IF EXISTS public.question_draft_context(uuid, uuid);
DROP TABLE IF EXISTS public.question_draft_log_table;
COMMIT;
