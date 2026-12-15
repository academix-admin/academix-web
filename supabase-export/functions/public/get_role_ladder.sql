-- schema:   public
-- function: get_role_ladder(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.get_role_ladder(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid     uuid;
  v_current uuid;
  v_active  boolean;
  v_metrics jsonb;
  v_pending jsonb;
BEGIN
  -- [gate] identity from the JWT, never a parameter (ACADEMIX_PLAN Part II 2.5).
  SELECT g.users_id INTO v_uid FROM public.gate_check(NULL, p_locale) g;
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING errcode = '28000';
  END IF;
  SELECT ut.roles_id INTO v_current FROM users_table ut WHERE ut.users_id = v_uid;
  IF v_current IS NULL THEN
    RAISE EXCEPTION 'not_authorized: no profile' USING errcode = '42501';
  END IF;

  v_active  := public.fetch_user_activation_status(v_uid);
  v_metrics := public.role_metrics(v_uid);
  SELECT jsonb_build_object('role_requests_id', q.role_requests_id, 'roles_id', q.roles_id,
                            'role_requests_created_at', q.role_requests_created_at)
    INTO v_pending
    FROM role_requests q WHERE q.users_id = v_uid AND q.role_requests_status = 'RoleRequest.pending';

  RETURN jsonb_build_object(
    'current_roles_id', v_current,
    'current_role_active', v_active,
    'metrics',          v_metrics,
    'pending_request',  v_pending,
    'roles', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'roles_id',        rt.roles_id,
               'roles_checker',   rt.roles_checker,
               'roles_level',     rt.roles_level,
               'roles_identity',  (SELECT translation FROM translate(rt.roles_identity, p_locale)),
               'roles_perks',     COALESCE(rt.roles_perks->p_locale, rt.roles_perks->'en', '[]'::jsonb),
               'role_route',      rq.role_requirements_route,
               'role_rules',      s.rules,
               'role_is_current', rt.roles_id = v_current,
               'role_eligible',   rq.role_requirements_route IN ('RoleRoute.earn', 'RoleRoute.verify')
                                  AND (rt.roles_id <> v_current OR NOT v_active)
                                  AND public.role_rules_met(s.rules)
                                  AND NOT (rq.role_requirements_route = 'RoleRoute.verify' AND v_pending IS NOT NULL)
             ) ORDER BY rt.roles_level), '[]'::jsonb)
      FROM roles_table rt
      JOIN role_requirements rq ON rq.roles_id = rt.roles_id
      CROSS JOIN LATERAL (SELECT public.role_rules_status(rq.role_requirements_rules, v_metrics) AS rules) s
      WHERE rt.roles_is_public)
  );
END
$function$;
