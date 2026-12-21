-- schema:   public
-- function: friend_remove(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.friend_remove(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
BEGIN
  DELETE FROM public.friend_table
   WHERE friend_low = least(v_me, p_user) AND friend_high = greatest(v_me, p_user)
     AND (friend_status = 'active' OR friend_requested_by = v_me);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'friends_not_found';
  END IF;
  RETURN jsonb_build_object('status', 'none');
END;
$function$;
