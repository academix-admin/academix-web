-- schema:   public
-- function: revoke_my_session(p_session_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.revoke_my_session(p_session_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'auth', 'public'
AS $function$
DECLARE
  v_deleted boolean;
BEGIN
  WITH del AS (
    DELETE FROM auth.sessions WHERE id = p_session_id AND user_id = auth.uid() RETURNING 1
  ), lock AS (
    DELETE FROM public.session_locks WHERE session_id = p_session_id AND user_id = auth.uid()
  )
  SELECT EXISTS(SELECT 1 FROM del) INTO v_deleted;

  -- Only log a revocation that actually happened: a no-op call (wrong id, or someone else's
  -- session) must not create a misleading audit entry.
  IF v_deleted THEN
    PERFORM public.log_security_event(
      'session.revoked', auth.uid(), p_session_id, 'system', NULL, NULL,
      jsonb_build_object('self_initiated', true)
    );
  END IF;

  RETURN v_deleted;
END;
$function$

