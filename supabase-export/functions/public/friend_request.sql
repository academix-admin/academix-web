-- schema:   public
-- function: friend_request(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.friend_request(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_lo uuid := least(v_me, p_user);
  v_hi uuid := greatest(v_me, p_user);
  v_row public.friend_table;
BEGIN
  IF p_user IS NULL OR NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = p_user) THEN
    RAISE EXCEPTION 'friends_not_found';
  END IF;
  IF p_user = v_me THEN
    RAISE EXCEPTION 'friends_self';
  END IF;
  SELECT * INTO v_row FROM public.friend_table WHERE friend_low = v_lo AND friend_high = v_hi FOR UPDATE;
  IF FOUND THEN
    IF v_row.friend_status = 'pending' AND v_row.friend_requested_by <> v_me THEN
      UPDATE public.friend_table SET friend_status = 'active', friend_since = now()
       WHERE friend_low = v_lo AND friend_high = v_hi;
      RETURN jsonb_build_object('status', 'active');
    END IF;
    RETURN jsonb_build_object('status', v_row.friend_status);
  END IF;
  IF (SELECT count(*) FROM public.friend_table
       WHERE friend_requested_by = v_me AND friend_source = 'request' AND friend_created > now() - interval '1 day') >= 50 THEN
    RAISE EXCEPTION 'friends_slow';
  END IF;
  INSERT INTO public.friend_table (friend_low, friend_high, friend_requested_by, friend_status, friend_source)
  VALUES (v_lo, v_hi, v_me, 'pending', 'request');
  RETURN jsonb_build_object('status', 'pending');
END;
$function$;
