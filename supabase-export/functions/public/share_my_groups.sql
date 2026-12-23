-- schema:   public
-- function: share_my_groups()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_my_groups()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: the groups you run and the groups you are in, newest activity first.
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  RETURN jsonb_build_object('status', 'Group.list', 'groups', COALESCE((
    SELECT jsonb_agg(x.g ORDER BY x.at DESC) FROM (
      SELECT jsonb_build_object(
               'group_id', g.share_group_id, 'name', g.share_group_name, 'code', CASE WHEN g.share_group_owner = v_uid THEN g.share_group_code END,
               'mine', g.share_group_owner = v_uid,
               'members', (SELECT count(*) FROM public.share_group_member_table m WHERE m.share_group_id = g.share_group_id),
               'quizzes', (SELECT count(*) FROM public.share_quiz_table q WHERE q.share_group_id = g.share_group_id AND q.share_quiz_status <> 'hidden'),
               'host', public.get_user_fields(g.share_group_owner, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])) AS g,
             GREATEST(g.share_group_created_at, COALESCE((SELECT max(q.share_quiz_created_at) FROM public.share_quiz_table q WHERE q.share_group_id = g.share_group_id), g.share_group_created_at)) AS at
      FROM public.share_group_table g
      WHERE g.share_group_closed_at IS NULL
        AND (g.share_group_owner = v_uid OR EXISTS (SELECT 1 FROM public.share_group_member_table m WHERE m.share_group_id = g.share_group_id AND m.users_id = v_uid))
    ) x), '[]'::jsonb));
END;
$function$;
