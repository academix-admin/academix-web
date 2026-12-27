BEGIN;
DROP FUNCTION IF EXISTS public.take_statement_turn(uuid);
DROP TABLE IF EXISTS public.statement_turn_table;
COMMIT;
