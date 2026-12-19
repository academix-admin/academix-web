-- Rollback of _d14_revoke_identity_checks.sql: the two checks callable by anyone again (as before
-- D14 step 3). Only for an emergency, such as an old client that cannot be replaced quickly.

BEGIN;

GRANT EXECUTE ON FUNCTION public.check_email_exist(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_phone_exist(text) TO anon, authenticated;

COMMIT;
