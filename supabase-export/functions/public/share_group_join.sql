-- schema:   public
-- function: share_group_join(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_group_join(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: join a group by its code (a guest too: the temporary account keeps the place on sign-up).
DECLARE v_uid uuid := auth.uid(); v_g public.share_group_table;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  SELECT * INTO v_g FROM public.share_group_table WHERE share_group_code = lower(btrim(coalesce(p_code, ''))) AND share_group_closed_at IS NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Group.not_found'); END IF;
  IF v_g.share_group_owner = v_uid THEN RETURN jsonb_build_object('status', 'Group.owner', 'group_id', v_g.share_group_id); END IF;
  INSERT INTO public.share_group_member_table (share_group_id, users_id) VALUES (v_g.share_group_id, v_uid) ON CONFLICT DO NOTHING;
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Group.joined' ELSE 'Group.already' END, 'group_id', v_g.share_group_id);
END;
$function$;
