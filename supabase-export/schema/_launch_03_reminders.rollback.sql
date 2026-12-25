BEGIN;
SELECT cron.unschedule('tonight-reminders');
DROP FUNCTION IF EXISTS public.reminder_set(boolean, text, text, jsonb, text), public.reminder_get(), public.push_device_forget(text), public.send_tonight_reminders(), public.push_devices_gone(text[]);
DROP TABLE IF EXISTS public.push_device_table, public.reminder_table;
ALTER TABLE public.scheduled_game_table DROP COLUMN IF EXISTS reminded_at;
DELETE FROM public.platform_config_table WHERE config_key IN ('push_sender_url', 'push_app');
COMMIT;
