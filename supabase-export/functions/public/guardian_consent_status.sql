-- schema:   public
-- function: guardian_consent_status()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.guardian_consent_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE v_uid uuid := auth.uid(); c guardian_consent_table;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Consent.not_signed_in'); END IF;
  SELECT * INTO c FROM guardian_consent_table WHERE users_id = v_uid AND status <> 'replaced' ORDER BY requested_at DESC LIMIT 1;
  RETURN jsonb_build_object(
    'status', 'Consent.ok',
    'needed', public._consent_needed(v_uid),
    'state', COALESCE(c.status, 'none'),
    'email', public._consent_mask(c.guardian_email),
    'requested_at', c.requested_at,
    'resend_at', CASE WHEN c.status = 'pending' THEN c.requested_at + interval '60 seconds' END);
END;
$function$

