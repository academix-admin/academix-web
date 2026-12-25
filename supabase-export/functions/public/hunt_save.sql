-- schema:   public
-- function: hunt_save(p jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.hunt_save(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_id uuid := nullif(p->>'hunt_id', '')::uuid;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Hunt.not_allowed'); END IF;
  IF coalesce(trim(p->>'title'), '') = '' THEN RETURN jsonb_build_object('status', 'Hunt.bad_request'); END IF;
  IF v_id IS NULL THEN
    INSERT INTO hunt_table (title, description, sponsor, image_url, starts_at, ends_at, status, created_by)
    VALUES (trim(p->>'title'), p->>'description', p->>'sponsor', p->>'image_url', coalesce((p->>'starts_at')::timestamptz, now()), (p->>'ends_at')::timestamptz,
            coalesce(p->>'status', 'draft'), auth.uid()) RETURNING hunt_id INTO v_id;
  ELSE
    UPDATE hunt_table SET title = trim(p->>'title'), description = p->>'description', sponsor = p->>'sponsor', image_url = p->>'image_url',
           starts_at = coalesce((p->>'starts_at')::timestamptz, starts_at), ends_at = (p->>'ends_at')::timestamptz, status = coalesce(p->>'status', status), updated_at = now()
     WHERE hunt_id = v_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Hunt.not_found'); END IF;
  END IF;
  RETURN jsonb_build_object('status', 'Hunt.saved', 'hunt_id', v_id);
END $function$

