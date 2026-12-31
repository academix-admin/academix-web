BEGIN;
CREATE OR REPLACE FUNCTION public.pin_take_try(p_user_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v personal.users_login_pin_table%ROWTYPE; v_count int; v_lock timestamptz;
BEGIN
  SELECT * INTO v FROM personal.users_login_pin_table WHERE users_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"state": "none"}'; END IF;
  IF v.locked_until > now() THEN RETURN jsonb_build_object('state', 'locked', 'locked_until', v.locked_until); END IF;
  IF coalesce(v.pin_hash, '') = '' THEN RETURN '{"state": "unset"}'; END IF;
  v_count := coalesce(v.failed_attempts, 0) + 1;
  v_lock := CASE WHEN v_count >= 5 THEN now() + interval '15 minutes' END;
  UPDATE personal.users_login_pin_table SET failed_attempts = v_count, locked_until = v_lock WHERE users_id = p_user_id;
  RETURN jsonb_build_object('state', 'go', 'pin_hash', v.pin_hash, 'left', greatest(0, 5 - v_count), 'locked_until', v_lock);
END $f$;
REVOKE ALL ON FUNCTION public.pin_take_try(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pin_take_try(uuid) TO service_role;
COMMIT;
