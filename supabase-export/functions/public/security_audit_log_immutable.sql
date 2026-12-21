-- schema:   public
-- function: security_audit_log_immutable()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.security_audit_log_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
  RAISE EXCEPTION 'security_audit_log is append-only (attempted %)', TG_OP
    USING errcode = '42501';
END;
$function$

