-- schema:   public
-- function: help_duty(p_on boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.help_duty(p_on boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  UPDATE help_agent_table SET on_duty = coalesce(p_on, on_duty), seen_at = now() WHERE users_id = auth.uid() AND active;
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Tell.ok' ELSE 'Tell.not_allowed' END);
END $function$

