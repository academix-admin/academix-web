BEGIN;
DROP TRIGGER IF EXISTS least_amount ON public.transaction_table;
DROP FUNCTION IF EXISTS public._least_amount_guard();
COMMIT;
