-- _pin_02_counted (security pass, 28 Dec 2026): the PIN services read the count of wrong tries, checked the PIN, then wrote the count. Many
-- tries sent at once all read the same count, so a burst could go past the limit of 5. Now a try is counted, under a lock on the person's
-- row, before the PIN is looked at; a right PIN clears the count. Used by verify_academix_pin and change_academix_pin.
-- Rollback: _pin_02_counted.rollback.sql, after the services are put back.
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
CREATE OR REPLACE FUNCTION public.pin_try_right(p_user_id uuid) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $f$
  UPDATE personal.users_login_pin_table SET failed_attempts = 0, locked_until = NULL WHERE users_id = p_user_id $f$;
REVOKE ALL ON FUNCTION public.pin_take_try(uuid), public.pin_try_right(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pin_take_try(uuid), public.pin_try_right(uuid) TO service_role;
NOTIFY pgrst, 'reload schema';
COMMIT;
