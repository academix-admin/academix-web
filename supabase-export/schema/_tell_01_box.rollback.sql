-- Takes the box away. The messages are kept: the tables are only closed, not dropped.
BEGIN;
SELECT cron.unschedule('tell-us-marks');
DROP FUNCTION IF EXISTS public.tell_us(text, text, text, text, text, text, text, text), public.tell_us_more(uuid, text), public.tell_us_mine(jsonb), public.tell_desk(text, jsonb), public.tell_take(uuid, boolean), public.tell_answer(uuid, text, boolean), public._tell_lines(uuid);
DELETE FROM public.notification_table WHERE kind = 'team_answer';
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
 ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset'));
COMMIT;
