-- schema:   public
-- function: fetch_roles(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.fetch_roles(p_locale text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
  -- Earned roles (ACADEMIX_PLAN Part VIII 3): every account starts at a sign-up role. Higher roles
  -- are earned or verified later through get_role_ladder / claim_role, never bought at sign-up.
  RETURN QUERY
  SELECT jsonb_build_object(
    'roles_id',         rt.roles_id,
    'roles_checker',    rt.roles_checker,
    'roles_level',      rt.roles_level,
    'roles_created_at', rt.roles_created_at,
    'roles_buy_in',     0,
    'roles_identity',   (SELECT translation FROM translate(rt.roles_identity, p_locale)),
    'roles_perks',      COALESCE(
                          rt.roles_perks->p_locale,
                          rt.roles_perks->'en',
                          '[]'::JSONB
                        )
  )
  FROM roles_table rt
  JOIN role_requirements rq ON rq.roles_id = rt.roles_id
  WHERE rt.roles_is_public = TRUE
    AND rq.role_requirements_route = 'RoleRoute.signup'
  ORDER BY rt.roles_level DESC;
END;
$function$;
