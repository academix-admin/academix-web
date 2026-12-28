-- Takes the question away; the list of people who asked to be told is kept (closed, not dropped).
BEGIN;
DROP FUNCTION IF EXISTS public._open_tell(), public.open_tell_me(boolean), public.what_is_open(text), public._open_here(text, uuid, text);
DELETE FROM public.notification_table WHERE kind = 'games_open';
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
 ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset', 'team_answer', 'desk_waiting'));
COMMIT;
NOTIFY pgrst, 'reload schema';
