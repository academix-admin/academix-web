-- Rollback for _share_03_guest_claim.sql. Attempts already moved stay with their accounts.
BEGIN;
DROP FUNCTION IF EXISTS public.share_claim(text);
DROP FUNCTION IF EXISTS public.share_claim_ticket();
DROP TABLE IF EXISTS public.share_claim_table;
COMMIT;
NOTIFY pgrst, 'reload schema';
