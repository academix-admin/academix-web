-- schema:   public
-- function: pin_take_try(p_user_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.pin_take_try(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v personal.users_login_pin_table%ROWTYPE; v_count int; v_lock timestamptz;
BEGIN
  SELECT * INTO v FROM personal.users_login_pin_table WHERE users_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"state": "none"}'; END IF;
  IF v.locked_until > now() THEN RETURN jsonb_build_object('state', 'locked', 'locked_until', v.locked_until); END IF;
  IF coalesce(v.pin_hash, '') = '' THEN RETURN '{"state": "unset"}'; END IF;
  v_count := CASE WHEN v.locked_until IS NULL THEN coalesce(v.failed_attempts, 0) ELSE 0 END + 1;
  v_lock := CASE WHEN v_count >= 5 THEN now() + interval '15 minutes' END;
  UPDATE personal.users_login_pin_table SET failed_attempts = v_count, locked_until = v_lock WHERE users_id = p_user_id;
  RETURN jsonb_build_object('state', 'go', 'pin_hash', v.pin_hash, 'left', greatest(0, 5 - v_count), 'locked_until', v_lock);
END $function$

