-- schema:   public
-- function: share_group_leave(p_group_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_group_leave(p_group_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: a member leaves; the owner closes the group instead (its quizzes and scores stay).
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  IF EXISTS (SELECT 1 FROM public.share_group_table WHERE share_group_id = p_group_id AND share_group_owner = v_uid) THEN
    UPDATE public.share_group_table SET share_group_closed_at = now() WHERE share_group_id = p_group_id AND share_group_closed_at IS NULL;
    RETURN jsonb_build_object('status', 'Group.closed');
  END IF;
  DELETE FROM public.share_group_member_table WHERE share_group_id = p_group_id AND users_id = v_uid;
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Group.left' ELSE 'Group.not_member' END);
END;
$function$

