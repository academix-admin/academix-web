-- schema:   public
-- function: fetch_role_ladder_public(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.fetch_role_ladder_public(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'roles_id',       rt.roles_id,
           'roles_checker',  rt.roles_checker,
           'roles_level',    rt.roles_level,
           'roles_identity', (SELECT translation FROM translate(rt.roles_identity, p_locale)),
           'roles_perks',    COALESCE(rt.roles_perks->p_locale, rt.roles_perks->'en', '[]'::jsonb),
           'role_route',     rq.role_requirements_route,
           'role_rules',     rq.role_requirements_rules
         ) ORDER BY rt.roles_level), '[]'::jsonb)
  FROM roles_table rt
  JOIN role_requirements rq ON rq.roles_id = rt.roles_id
  WHERE rt.roles_is_public
$function$;
