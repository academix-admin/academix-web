BEGIN;
DROP FUNCTION IF EXISTS public.get_daily_fact(text);
DROP TABLE IF EXISTS public.daily_fact_table;
COMMIT;
