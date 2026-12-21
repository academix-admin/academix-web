-- schema:   public
-- function: friend_respond(p_user uuid, p_accept boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.friend_respond(p_user uuid, p_accept boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_lo uuid := least(v_me, p_user);
  v_hi uuid := greatest(v_me, p_user);
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.friend_table
                  WHERE friend_low = v_lo AND friend_high = v_hi AND friend_status = 'pending' AND friend_requested_by <> v_me) THEN
    RAISE EXCEPTION 'friends_not_found';
  END IF;
  IF p_accept THEN
    UPDATE public.friend_table SET friend_status = 'active', friend_since = now()
     WHERE friend_low = v_lo AND friend_high = v_hi;
    RETURN jsonb_build_object('status', 'active');
  END IF;
  DELETE FROM public.friend_table WHERE friend_low = v_lo AND friend_high = v_hi;
  RETURN jsonb_build_object('status', 'none');
END;
$function$;
