-- schema:   public
-- function: staff_list()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.staff_list()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN NOT _is_examiner(auth.uid()) THEN '{"status": "Staff.not_allowed"}'::jsonb ELSE jsonb_build_object('status', 'Staff.ok', 'items', coalesce((
    SELECT jsonb_agg(jsonb_build_object('id', u.users_id, 'name', u.users_names, 'username', u.users_username, 'image', u.users_image, 'admin', x.admin, 'me', u.users_id = auth.uid(), 'jobs', to_jsonb(x.jobs), 'last', p.password_at) ORDER BY x.admin DESC, u.users_names)
      FROM (SELECT y.id, bool_or(y.admin) AS admin, array_agg(DISTINCT y.job) FILTER (WHERE y.job IS NOT NULL) AS jobs FROM (
              SELECT a.users_id AS id, true AS admin, NULL::text AS job FROM users_table a JOIN roles_table r USING (roles_id) WHERE r.roles_checker = 'Roles.administrator'
              UNION ALL SELECT s.users_id, false, j FROM staff_table s, unnest(s.jobs) j WHERE s.active
              UNION ALL SELECT h.users_id, false, 'help' FROM help_agent_table h WHERE h.active) y GROUP BY y.id) x
      JOIN users_table u ON u.users_id = x.id LEFT JOIN staff_pass_table p ON p.users_id = x.id), '[]')) END $function$

