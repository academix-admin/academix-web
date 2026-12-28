-- schema:   public
-- function: consent_allowed_path(p_path text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.consent_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: what an account waiting for a guardian may still call (the consent screen and the session).
  SELECT coalesce(p_path, '') ~ '^/rpc/(guardian_consent_[a-z_]+|get_user_record|get_user_login_record|get_partial_user_record|sign_in_contact|recovery_contact|has_login_pin|session_[a-z_]+|register_session_device|get_my_sessions|revoke_my_session|location_gate|gate_new_session)$';
$function$

