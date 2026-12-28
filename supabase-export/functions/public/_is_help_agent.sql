-- schema:   public
-- function: _is_help_agent(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._is_help_agent(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT p_user IS NOT NULL AND (EXISTS (SELECT 1 FROM help_agent_table WHERE users_id = p_user AND active) OR _is_examiner(p_user)) $function$

