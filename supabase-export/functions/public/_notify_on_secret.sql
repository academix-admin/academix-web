-- schema:   public
-- function: _notify_on_secret()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._notify_on_secret()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_pin boolean := TG_TABLE_NAME = 'users_login_pin_table'; v_user uuid; v_kind text;
BEGIN
  IF v_pin THEN v_user := NEW.users_id; v_kind := 'pin_changed'; ELSE v_user := NEW.id; v_kind := 'password_changed'; END IF;
  PERFORM public._notify(v_user, v_kind, v_kind || ':' || floor(extract(epoch FROM clock_timestamp()))::bigint, '{}'::jsonb);
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_secret: %', SQLERRM; RETURN NULL;
END $function$

