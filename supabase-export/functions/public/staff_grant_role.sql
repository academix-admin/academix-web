-- schema:   public
-- function: staff_grant_role(p_users_id uuid, p_roles_id uuid, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.staff_grant_role(p_users_id uuid, p_roles_id uuid, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_staff  uuid := auth.uid();
  v_from   uuid;
  v_access jsonb;
  v_route  text;
BEGIN
  IF v_staff IS NULL OR NOT public.is_academix_staff(v_staff) THEN
    RAISE EXCEPTION 'not_authorized: staff only' USING errcode = '42501';
  END IF;
  IF p_users_id = v_staff THEN
    RAISE EXCEPTION 'not_authorized: staff cannot grant themselves a role' USING errcode = '42501';
  END IF;
  SELECT rq.role_requirements_route, rt.roles_access INTO v_route, v_access
    FROM roles_table rt JOIN role_requirements rq ON rq.roles_id = rt.roles_id
   WHERE rt.roles_id = p_roles_id AND rt.roles_is_public;
  IF v_route IS DISTINCT FROM 'RoleRoute.invite' THEN
    RETURN jsonb_build_object('status', 'RoleInvite.not_invite_only');
  END IF;
  SELECT ut.roles_id INTO v_from FROM users_table ut WHERE ut.users_id = p_users_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'RoleInvite.user_not_found');
  END IF;
  IF v_from = p_roles_id THEN
    RETURN jsonb_build_object('status', 'RoleInvite.current');
  END IF;
  UPDATE users_table
     SET roles_id = p_roles_id, users_roles_access = v_access, users_updated_at = now()
   WHERE users_id = p_users_id;
  INSERT INTO role_grants (users_id, roles_id_from, roles_id_to, role_grants_reason, role_grants_by, role_grants_note)
  VALUES (p_users_id, v_from, p_roles_id, 'RoleGrant.invited', v_staff, left(p_note, 1000));
  RETURN jsonb_build_object('status', 'RoleInvite.granted');
END
$function$;
