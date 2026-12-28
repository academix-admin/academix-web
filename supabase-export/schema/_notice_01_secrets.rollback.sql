BEGIN;
DROP TRIGGER IF EXISTS password_told ON auth.users;
DROP TRIGGER IF EXISTS pin_told ON personal.users_login_pin_table;
DROP FUNCTION IF EXISTS public._notify_on_secret();
DELETE FROM public.notification_table WHERE kind IN ('password_changed', 'pin_changed');
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
 ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset', 'team_answer', 'desk_waiting', 'games_open'));
COMMIT;
