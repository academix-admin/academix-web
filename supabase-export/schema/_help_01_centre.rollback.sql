-- Takes the help centre away. What people wrote and sent is kept: the tables and the store are only closed, not dropped.
BEGIN;
SELECT cron.unschedule('tell-us-tidy');
DROP POLICY IF EXISTS help_add ON storage.objects;
DROP POLICY IF EXISTS help_see ON storage.objects;
DO $$ DECLARE f text; BEGIN FOR f IN SELECT oid::regprocedure::text FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('_is_help_agent', '_help_name', '_help_nudge', '_help_call', '_tell_line', '_tell_last', '_tell_new', '_tell_wrong', 'help_picture_room', 'help_picture_ok', 'tell_us', 'tell_us_more', 'tell_us_sorted', 'tell_us_mine', 'tell_thread', 'tell_desk', 'tell_take', 'tell_answer', 'help_person', 'help_public', 'help_me', 'help_duty', 'help_agents', 'help_agent_save', 'help_status_save') LOOP EXECUTE 'DROP FUNCTION ' || f; END LOOP; END $$;
DELETE FROM public.notification_table WHERE kind IN ('team_answer', 'desk_waiting');
ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
 ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight',
  'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked', 'pin_reset'));
COMMIT;
NOTIFY pgrst, 'reload schema';
