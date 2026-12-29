-- schema:   public
-- function: staff_find(p_username text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.staff_find(p_username text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN NOT _is_examiner(auth.uid()) THEN '{"status": "Staff.not_allowed"}'::jsonb ELSE coalesce((
    SELECT jsonb_build_object('status', 'Staff.ok', 'id', users_id, 'name', users_names, 'username', users_username, 'image', users_image, 'admin', _is_examiner(users_id))
      FROM users_table WHERE lower(ltrim(users_username, '@')) = lower(btrim(p_username, ' @'))), '{"status": "Staff.no_person"}') END $function$

