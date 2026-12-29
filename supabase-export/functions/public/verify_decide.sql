-- schema:   public
-- function: verify_decide(p_request uuid, p_ok boolean, p_reason text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.verify_decide(p_request uuid, p_ok boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := auth.uid(); r verify_request_table;
BEGIN
  IF NOT public._may('creators') THEN RETURN '{"status": "Verify.not_allowed"}'; END IF;
  IF p_ok IS NULL OR (NOT p_ok AND (p_reason IS NULL OR p_reason NOT IN ('link', 'name', 'number', 'other'))) THEN RETURN '{"status": "Verify.reason_needed"}'; END IF;
  UPDATE verify_request_table SET status = CASE WHEN p_ok THEN 'approved' ELSE 'declined' END, reason = CASE WHEN NOT p_ok THEN p_reason END, decided_at = now(), decided_by = v_uid
   WHERE verify_request_id = p_request AND status = 'waiting' AND users_id <> v_uid RETURNING * INTO r;   -- never your own
  IF NOT FOUND THEN RETURN '{"status": "Verify.gone"}'; END IF;
  IF p_ok THEN
    INSERT INTO verified_table (users_id, kind, link, number, verified_by) VALUES (r.users_id, r.kind, r.link, r.number, v_uid)
    ON CONFLICT (users_id) DO UPDATE SET kind = excluded.kind, link = excluded.link, number = excluded.number, verified_at = now(), verified_by = v_uid, ended_at = NULL, ended_why = NULL;
  END IF;
  PERFORM _notify(r.users_id, CASE WHEN p_ok THEN 'verified' ELSE 'verify_no' END, 'verify:' || r.verify_request_id, jsonb_build_object('seal', r.kind, 'reason', r.reason));
  RETURN '{"status": "Verify.ok"}';
END $function$

