BEGIN;
SELECT cron.unschedule('notification-cleanup');
DROP TRIGGER IF EXISTS notify_on_game ON public.pools_table;
DROP TRIGGER IF EXISTS notify_on_money ON public.transaction_table;
DROP TRIGGER IF EXISTS notify_on_credit ON public.redeem_code_table;
DROP TRIGGER IF EXISTS notify_on_friend ON public.friend_table;
DROP FUNCTION IF EXISTS public.notification_list(text, jsonb, int), public.notification_unread(), public.notification_read(timestamptz),
  public._notify_on_game(), public._notify_on_money(), public._notify_on_credit(), public._notify_on_friend(), public._notify(uuid, text, text, jsonb);
DROP TABLE IF EXISTS public.notification_table;
COMMIT;
