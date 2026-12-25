-- schema:   public
-- function: notification_unread()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.notification_unread()
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT count(*)::int FROM (SELECT 1 FROM notification_table WHERE users_id = auth.uid() AND read_at IS NULL LIMIT 100) x
$function$

