-- Give back first (`_balance_unclear`) anything that should come back: this drops the record of it.
BEGIN;
DROP FUNCTION public._balance_clear(jsonb, text), public._balance_unclear(uuid);
DROP TABLE public.balance_clear_table;
COMMIT;
