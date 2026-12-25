-- schema:   public
-- function: verify_status()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.verify_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account(); r verify_request_table; v verified_table;
BEGIN
  SELECT * INTO v FROM verified_table WHERE users_id = v_uid;
  SELECT * INTO r FROM verify_request_table WHERE users_id = v_uid ORDER BY created_at DESC LIMIT 1;
  RETURN jsonb_build_object('status', 'Verify.ok', 'seal', _seal(v_uid), 'ended', CASE WHEN v.ended_at IS NOT NULL THEN v.ended_why END, 'adult', _share_is_adult(v_uid),
    'code', _verify_code(v_uid), 'name', (SELECT users_names FROM users_table WHERE users_id = v_uid),
    'request', CASE WHEN r.status IN ('waiting', 'declined') THEN jsonb_build_object('id', r.verify_request_id, 'kind', r.kind, 'link', r.link, 'number', r.number, 'status', r.status, 'reason', r.reason) END);
END $function$

