-- schema:   public
-- function: verify_withdraw()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.verify_withdraw()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  UPDATE verify_request_table SET status = 'withdrawn', decided_at = now() WHERE users_id = _share_account() AND status = 'waiting';
  RETURN '{"status": "Verify.ok"}';
END $function$

