-- schema:   public
-- function: help_picture_ok(p_name text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.help_picture_ok(p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT auth.uid() IS NOT NULL AND (split_part(p_name, '/', 1) = auth.uid()::text OR EXISTS (SELECT 1 FROM tell_us_line_table l JOIN tell_us_table t USING (tell_id)
    WHERE l.picture = p_name AND ((t.users_id = auth.uid() AND NOT l.note) OR _is_help_agent(auth.uid())))) $function$

