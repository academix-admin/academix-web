-- schema:   public
-- function: _notify_on_friend()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._notify_on_friend()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_other uuid := CASE WHEN NEW.friend_requested_by = NEW.friend_low THEN NEW.friend_high ELSE NEW.friend_low END;
        v_to uuid; v_about uuid; v_kind text;
BEGIN
  IF NEW.friend_status = 'pending' AND TG_OP = 'INSERT' THEN
    v_to := v_other; v_about := NEW.friend_requested_by; v_kind := 'friend_request';
  ELSIF NEW.friend_status = 'active' AND TG_OP = 'INSERT' AND NEW.friend_source = 'referral' THEN
    v_to := v_other; v_about := NEW.friend_requested_by; v_kind := 'friend_joined';
  ELSIF NEW.friend_status = 'active' AND TG_OP = 'UPDATE' AND OLD.friend_status = 'pending' THEN
    v_to := NEW.friend_requested_by; v_about := v_other; v_kind := 'friend_accepted';
  ELSE RETURN NULL; END IF;
  PERFORM _notify(v_to, v_kind, v_kind || ':' || v_about,
    (SELECT jsonb_build_object('users_id', users_id, 'name', users_names, 'image', users_image) FROM users_table WHERE users_id = v_about));
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_friend: %', SQLERRM; RETURN NULL;
END $function$

