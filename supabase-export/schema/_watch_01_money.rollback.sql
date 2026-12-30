BEGIN;
SELECT cron.unschedule('money-watch');
DROP FUNCTION public.money_watch_desk(), public.money_watch_known(text, text, numeric, text), public._money_watch(), public._money_found(), public._backup_done(bigint, bigint);
DROP TABLE public.money_watch_table, public.money_watch_run_table, public.backup_run_table;
DELETE FROM public.notification_table WHERE kind = 'money_watch';
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
  ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight', 'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked',
   'pin_reset', 'team_answer', 'desk_waiting', 'games_open', 'password_changed', 'pin_changed', 'grow'));
NOTIFY pgrst, 'reload schema';
COMMIT;
