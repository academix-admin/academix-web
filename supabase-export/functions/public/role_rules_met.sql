-- schema:   public
-- function: role_rules_met(p_status jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.role_rules_met(p_status jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p_status) e WHERE NOT COALESCE((e->>'met')::boolean, false))
$function$;
