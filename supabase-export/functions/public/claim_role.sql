-- schema:   public
-- function: claim_role(p_roles_id uuid, p_note text, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.claim_role(p_roles_id uuid, p_note text DEFAULT NULL::text, p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid       uuid;
  v_from      uuid;
  v_route     text;
  v_rules     jsonb;
  v_access    jsonb;
  v_metrics   jsonb;
  v_status    jsonb;
  v_pending   uuid;
  v_request   uuid;
BEGIN
  SELECT g.users_id INTO v_uid FROM public.gate_check(NULL, p_locale) g;
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING errcode = '28000';
  END IF;

  -- Serialise claims per person.
  SELECT ut.roles_id INTO v_from FROM users_table ut WHERE ut.users_id = v_uid FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_authorized: no profile' USING errcode = '42501';
  END IF;

  SELECT rq.role_requirements_route, rq.role_requirements_rules, rt.roles_access
    INTO v_route, v_rules, v_access
    FROM roles_table rt JOIN role_requirements rq ON rq.roles_id = rt.roles_id
   WHERE rt.roles_id = p_roles_id AND rt.roles_is_public;
  IF NOT FOUND OR v_route NOT IN ('RoleRoute.earn', 'RoleRoute.verify') THEN
    RETURN jsonb_build_object('status', 'RoleClaim.unavailable');
  END IF;
  -- Holding a role is not enough: an account that chose a paid role before earned roles, and
  -- never paid, holds it without it being active. It may earn it like anyone else.
  IF v_from = p_roles_id AND public.fetch_user_activation_status(v_uid) THEN
    RETURN jsonb_build_object('status', 'RoleClaim.current');
  END IF;

  v_metrics := public.role_metrics(v_uid);
  v_status  := public.role_rules_status(v_rules, v_metrics);
  IF NOT public.role_rules_met(v_status) THEN
    RETURN jsonb_build_object('status', 'RoleClaim.not_eligible', 'role_rules', v_status);
  END IF;

  IF v_route = 'RoleRoute.earn' THEN
    UPDATE users_table
       SET roles_id = p_roles_id, users_roles_access = v_access, users_updated_at = now()
     WHERE users_id = v_uid;
    INSERT INTO role_grants (users_id, roles_id_from, roles_id_to, role_grants_reason, role_grants_evidence)
    VALUES (v_uid, v_from, p_roles_id, 'RoleGrant.earned', jsonb_build_object('metrics', v_metrics, 'rules', v_status));
    RETURN jsonb_build_object('status', 'RoleClaim.granted', 'roles_id', p_roles_id);
  END IF;

  SELECT q.role_requests_id INTO v_pending
    FROM role_requests q WHERE q.users_id = v_uid AND q.role_requests_status = 'RoleRequest.pending';
  IF v_pending IS NOT NULL THEN
    RETURN jsonb_build_object('status', 'RoleClaim.pending', 'role_requests_id', v_pending);
  END IF;
  INSERT INTO role_requests (users_id, roles_id, role_requests_note, role_requests_evidence)
  VALUES (v_uid, p_roles_id, left(p_note, 1000), jsonb_build_object('metrics', v_metrics, 'rules', v_status))
  RETURNING role_requests_id INTO v_request;
  RETURN jsonb_build_object('status', 'RoleClaim.requested', 'role_requests_id', v_request);
END
$function$;
