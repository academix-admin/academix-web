-- Credit runs out as before; what was kept gets its usual time from now.
BEGIN;
DROP TRIGGER IF EXISTS credit_keeps ON public.redeem_code_table;
UPDATE public.redeem_code_table SET redeem_code_expires = now() + redeem_code_kept WHERE redeem_code_kept IS NOT NULL;
DROP FUNCTION IF EXISTS public._credit_turn(), public._credit_keeps(), public._games_open_for(uuid);
DROP INDEX IF EXISTS public.redeem_code_kept_idx;
ALTER TABLE public.redeem_code_table DROP COLUMN IF EXISTS redeem_code_kept;
COMMIT;
