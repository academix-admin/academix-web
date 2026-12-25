-- schema:   public
-- function: push_device_forget(p_address text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.push_device_forget(p_address text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  DELETE FROM push_device_table WHERE address = p_address AND users_id = auth.uid()
$function$

