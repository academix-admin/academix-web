-- Undoes _pin_01_reset. The column stays (it says who is waiting; without the trigger nothing reads it), and so does the notice kind (rows may use it).
-- Put the old change_academix_pin back first: its reset asks reset_login_pin.
BEGIN;
DROP TRIGGER IF EXISTS withdraw_hold ON public.transaction_table;
DROP FUNCTION IF EXISTS public._withdraw_hold_guard();
DROP FUNCTION IF EXISTS public.reset_login_pin(uuid, uuid, text);
COMMIT;
