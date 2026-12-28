-- _notice_01_secrets: people are told, in their notifications, when their password or PIN changes (ACADEMIX_PLAN XII.7, 28 Dec 2026).
-- Kept in the database, so it is told however the change was made: website, app or by hand. The sign-in service already sends an email
-- for a password. A forgotten PIN keeps its own notice (pin_reset, _pin_01), and a first PIN tells nobody. Rollback: _notice_01_secrets.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
 ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset', 'team_answer', 'desk_waiting', 'games_open',
  'password_changed', 'pin_changed'));

-- Never stops the change itself: a notice that cannot be written is only logged.
CREATE OR REPLACE FUNCTION public._notify_on_secret() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_pin boolean := TG_TABLE_NAME = 'users_login_pin_table'; v_user uuid; v_kind text;
BEGIN
  IF v_pin THEN v_user := NEW.users_id; v_kind := 'pin_changed'; ELSE v_user := NEW.id; v_kind := 'password_changed'; END IF;
  PERFORM public._notify(v_user, v_kind, v_kind || ':' || floor(extract(epoch FROM clock_timestamp()))::bigint, '{}'::jsonb);
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_secret: %', SQLERRM; RETURN NULL;
END $f$;
REVOKE ALL ON FUNCTION public._notify_on_secret() FROM PUBLIC, anon, authenticated;

-- A first password (somebody who came with Google) is told too, unless the account is being made right now.
DROP TRIGGER IF EXISTS password_told ON auth.users;
CREATE TRIGGER password_told AFTER UPDATE OF encrypted_password ON auth.users FOR EACH ROW
  WHEN (NEW.encrypted_password IS DISTINCT FROM OLD.encrypted_password AND COALESCE(NEW.encrypted_password, '') <> ''
        AND (COALESCE(OLD.encrypted_password, '') <> '' OR OLD.created_at < now() - interval '1 hour'))
  EXECUTE FUNCTION public._notify_on_secret();
DROP TRIGGER IF EXISTS pin_told ON personal.users_login_pin_table;
CREATE TRIGGER pin_told AFTER UPDATE OF pin_hash ON personal.users_login_pin_table FOR EACH ROW
  WHEN (OLD.pin_hash IS NOT NULL AND NEW.pin_hash IS NOT NULL AND NEW.pin_hash <> OLD.pin_hash AND NEW.withdraw_hold_until IS NOT DISTINCT FROM OLD.withdraw_hold_until)
  EXECUTE FUNCTION public._notify_on_secret();
COMMIT;
