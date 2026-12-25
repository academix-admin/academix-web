-- schema:   public
-- function: guardian_consent_view(p_token text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.guardian_consent_view(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE c guardian_consent_table; v_name text; v_age int;
BEGIN
  SELECT * INTO c FROM guardian_consent_table
   WHERE token_hash = encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex');
  IF c.consent_id IS NULL OR c.status = 'replaced' THEN RETURN jsonb_build_object('status', 'Consent.link_invalid'); END IF;
  IF c.status = 'pending' AND c.requested_at < now() - interval '14 days' THEN RETURN jsonb_build_object('status', 'Consent.link_expired'); END IF;
  SELECT split_part(trim(u.users_names), ' ', 1),
         CASE WHEN u.users_dob ~ '^\d{4}-\d{2}-\d{2}' THEN extract(year FROM age(current_date, substr(u.users_dob, 1, 10)::date))::int END
    INTO v_name, v_age FROM users_table u WHERE u.users_id = c.users_id;
  RETURN jsonb_build_object('status', 'Consent.view', 'state', c.status, 'child_name', v_name, 'child_age', v_age,
                            'guardian_name', c.guardian_name, 'decided_at', c.decided_at, 'locale', c.locale);
END;
$function$

