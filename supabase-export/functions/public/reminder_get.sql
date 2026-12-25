-- schema:   public
-- function: reminder_get()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reminder_get()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('status', 'Reminder.ok', 'on', coalesce((SELECT tonight FROM reminder_table WHERE users_id = auth.uid()), false),
    'app', coalesce((SELECT config_value = 'on' FROM platform_config_table WHERE config_key = 'push_app'), false))
$function$

