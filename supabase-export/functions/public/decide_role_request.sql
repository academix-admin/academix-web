-- schema:   public
-- function: decide_role_request(p_role_requests_id uuid, p_approve boolean, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.decide_role_request(p_role_requests_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_staff  uuid := auth.uid();
  v_req    role_requests%ROWTYPE;
  v_from   uuid;
  v_access jsonb;
  v_route  text;
BEGIN
  IF v_staff IS NULL OR NOT public.is_academix_staff(v_staff) THEN
    RAISE EXCEPTION 'not_authorized: staff only' USING errcode = '42501';
  END IF;
  SELECT * INTO v_req FROM role_requests WHERE role_requests_id = p_role_requests_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'RoleDecision.not_found');
  END IF;
  IF v_req.role_requests_status <> 'RoleRequest.pending' THEN
    RETURN jsonb_build_object('status', 'RoleDecision.already_decided');
  END IF;
  IF v_req.users_id = v_staff THEN
    RAISE EXCEPTION 'not_authorized: staff cannot decide their own request' USING errcode = '42501';
  END IF;

  IF NOT p_approve THEN
    UPDATE role_requests
       SET role_requests_status = 'RoleRequest.rejected', role_requests_decided_by = v_staff,
           role_requests_decided_at = now(), role_requests_decision_note = left(p_note, 1000)
     WHERE role_requests_id = p_role_requests_id;
    RETURN jsonb_build_object('status', 'RoleDecision.rejected');
  END IF;

  SELECT rq.role_requirements_route, rt.roles_access INTO v_route, v_access
    FROM roles_table rt JOIN role_requirements rq ON rq.roles_id = rt.roles_id
   WHERE rt.roles_id = v_req.roles_id AND rt.roles_is_public;
  IF v_route IS DISTINCT FROM 'RoleRoute.verify' THEN
    RETURN jsonb_build_object('status', 'RoleDecision.role_unavailable');
  END IF;

  SELECT ut.roles_id INTO v_from FROM users_table ut WHERE ut.users_id = v_req.users_id FOR UPDATE;
  UPDATE users_table
     SET roles_id = v_req.roles_id, users_roles_access = v_access, users_updated_at = now()
   WHERE users_id = v_req.users_id;
  INSERT INTO role_grants (users_id, roles_id_from, roles_id_to, role_grants_reason, role_grants_evidence, role_grants_by, role_grants_note)
  VALUES (v_req.users_id, v_from, v_req.roles_id, 'RoleGrant.verified',
          jsonb_build_object('role_requests_id', v_req.role_requests_id, 'request_evidence', v_req.role_requests_evidence),
          v_staff, left(p_note, 1000));
  UPDATE role_requests
     SET role_requests_status = 'RoleRequest.approved', role_requests_decided_by = v_staff,
         role_requests_decided_at = now(), role_requests_decision_note = left(p_note, 1000)
   WHERE role_requests_id = p_role_requests_id;
  RETURN jsonb_build_object('status', 'RoleDecision.approved');
END
$function$;
