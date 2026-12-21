-- schema:   public
-- function: log_security_event(p_event_type text, p_users_id uuid, p_session_id uuid, p_source text, p_ip text, p_user_agent text, p_detail jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.log_security_event(p_event_type text, p_users_id uuid DEFAULT NULL::uuid, p_session_id uuid DEFAULT NULL::uuid, p_source text DEFAULT 'system'::text, p_ip text DEFAULT NULL::text, p_user_agent text DEFAULT NULL::text, p_detail jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  INSERT INTO public.security_audit_log
    (event_type, users_id, session_id, source, ip, user_agent, detail)
  VALUES
    (p_event_type, p_users_id, p_session_id, coalesce(p_source,'system'), p_ip, p_user_agent,
     coalesce(p_detail, '{}'::jsonb));
EXCEPTION WHEN OTHERS THEN
  -- Logging must NEVER break the operation it is observing. A failure to record a sign-in must not
  -- prevent the sign-in. Swallow deliberately; a missing row is far cheaper than a blocked user.
  RETURN;
END;
$function$

