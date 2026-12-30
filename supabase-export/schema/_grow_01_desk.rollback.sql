BEGIN;
SELECT cron.unschedule('grow-round');
DROP FUNCTION public.grow_desk(), public.grow_mode(text, text), public.grow_decide(uuid, boolean), public.grow_link_save(text, text, text), public.grow_came(text), public.grow_open(text),
  public._grow_round(), public._grow_send(uuid, uuid), public._grow_result(text), public._grow_who(text, int), public._grow_active(uuid, timestamptz, timestamptz);
DROP TABLE public.grow_told_table, public.grow_run_table, public.grow_play_table, public.grow_from_table, public.grow_open_table, public.grow_link_table;
DELETE FROM public.notification_table WHERE kind = 'grow';
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
  ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight', 'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked',
   'pin_reset', 'team_answer', 'desk_waiting', 'games_open', 'password_changed', 'pin_changed'));
NOTIFY pgrst, 'reload schema';
COMMIT;
