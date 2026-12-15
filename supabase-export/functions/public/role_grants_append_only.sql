-- schema:   public
-- function: role_grants_append_only()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.role_grants_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN
  RAISE EXCEPTION 'role_grants is append-only: % is not allowed', TG_OP USING errcode = '42501';
END
$function$;
