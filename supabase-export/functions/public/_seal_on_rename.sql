-- schema:   public
-- function: _seal_on_rename()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._seal_on_rename()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM _seal_end(NEW.users_id, 'name');
  UPDATE verify_request_table SET status = 'withdrawn', decided_at = now() WHERE users_id = NEW.users_id AND status = 'waiting';
  RETURN NULL;
END $function$

