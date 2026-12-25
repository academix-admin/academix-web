-- schema:   public
-- function: guardian_consent_decide(p_token text, p_decision text, p_guardian_name text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.guardian_consent_decide(p_token text, p_decision text, p_guardian_name text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE c guardian_consent_table; v_name text := nullif(trim(coalesce(p_guardian_name, '')), '');
BEGIN
  SELECT * INTO c FROM guardian_consent_table
   WHERE token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex') FOR UPDATE;
  IF c.consent_id IS NULL OR c.status = 'replaced' THEN RETURN jsonb_build_object('status', 'Consent.link_invalid'); END IF;
  IF p_decision IN ('approve', 'decline') THEN
    IF c.status <> 'pending' THEN RETURN jsonb_build_object('status', 'Consent.already', 'state', c.status); END IF;
    IF c.requested_at < now() - interval '14 days' THEN RETURN jsonb_build_object('status', 'Consent.link_expired'); END IF;
    IF p_decision = 'approve' AND (v_name IS NULL OR length(v_name) < 2 OR length(v_name) > 80) THEN
      RETURN jsonb_build_object('status', 'Consent.name_needed');
    END IF;
    UPDATE guardian_consent_table SET status = CASE WHEN p_decision = 'approve' THEN 'approved' ELSE 'declined' END,
           guardian_name = v_name, decided_at = now() WHERE consent_id = c.consent_id;
    RETURN jsonb_build_object('status', 'Consent.done', 'state', CASE WHEN p_decision = 'approve' THEN 'approved' ELSE 'declined' END);
  ELSIF p_decision = 'withdraw' THEN
    IF c.status <> 'approved' THEN RETURN jsonb_build_object('status', 'Consent.already', 'state', c.status); END IF;
    UPDATE guardian_consent_table SET status = 'withdrawn', withdrawn_at = now() WHERE consent_id = c.consent_id;
    RETURN jsonb_build_object('status', 'Consent.done', 'state', 'withdrawn');
  END IF;
  RETURN jsonb_build_object('status', 'Consent.bad_decision');
END;
$function$

