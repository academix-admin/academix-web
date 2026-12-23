BEGIN;
DROP FUNCTION IF EXISTS public.bank_publish(uuid, uuid);
DROP TABLE IF EXISTS public.question_bank_category_table;
ALTER TABLE public.question_bank_topic_table DROP COLUMN IF EXISTS bank_topic_published_topic_id;
COMMIT;
