-- schema:   public
-- function: guest_allowed_path(p_path text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: a guardian may approve from a browser that holds a guest session.
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$' OR coalesce(p_path, '') ~ '^/rpc/(guardian_consent_(view|decide)|sign_in_contact|recovery_contact|sign_up_ticket)$';
$function$

