-- schema:   public
-- function: notification_read(p_up_to timestamp with time zone)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.notification_read(p_up_to timestamp with time zone)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  UPDATE notification_table SET read_at = now() WHERE users_id = auth.uid() AND read_at IS NULL AND created_at <= p_up_to;
  RETURN notification_unread();
END $function$

