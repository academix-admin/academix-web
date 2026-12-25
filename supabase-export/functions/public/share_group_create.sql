-- schema:   public
-- function: share_group_create(p_name text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_group_create(p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: a named group (Class 3B, Youth Fellowship) for anyone with an account; 20 at most.
DECLARE v_uid uuid := auth.uid(); v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'); v_id uuid; v_code text;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;  -- _try_01: guests too (3 open)
  -- _try_02: a guest's first group is free to try; the next one asks them to sign up.
  IF public.is_guest() AND EXISTS (SELECT 1 FROM public.share_group_table WHERE share_group_owner = v_uid) THEN
    RETURN jsonb_build_object('status', 'Group.sign_up_to_continue');
  END IF;
  IF char_length(v_name) NOT BETWEEN 3 AND 60 THEN RETURN jsonb_build_object('status', 'Group.name_length'); END IF;
  IF (SELECT count(*) FROM public.share_group_table WHERE share_group_owner = v_uid AND share_group_closed_at IS NULL) >= (CASE WHEN public.is_guest() THEN 3 ELSE 20 END) THEN
    RETURN jsonb_build_object('status', 'Group.limit');
  END IF;
  v_code := public._share_group_code();
  INSERT INTO public.share_group_table (share_group_owner, share_group_name, share_group_code) VALUES (v_uid, v_name, v_code)
  RETURNING share_group_id INTO v_id;
  RETURN jsonb_build_object('status', 'Group.created', 'group_id', v_id, 'code', v_code);
END;
$function$

