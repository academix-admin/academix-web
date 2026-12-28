-- schema:   public
-- function: picture_desk_set(p_kind text, p_key text, p_picture text, p_beat text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.picture_desk_set(p_kind text, p_key text, p_picture text DEFAULT NULL::text, p_beat text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := auth.uid(); v_key text := lower(btrim(p_key)); v_old picture_desk_table;
BEGIN
  IF NOT _is_examiner(v_uid) THEN RETURN '{"status": "Pictures.not_allowed"}'; END IF;
  IF p_kind IS NULL OR p_kind NOT IN ('place', 'word') OR v_key IS NULL OR char_length(v_key) NOT BETWEEN 2 AND 80 THEN RETURN '{"status": "Pictures.bad"}'; END IF;
  PERFORM pg_advisory_xact_lock(hashtext('picture_desk:' || p_kind || ':' || v_key));
  SELECT * INTO v_old FROM picture_desk_table WHERE kind = p_kind AND key = v_key ORDER BY choice_id DESC LIMIT 1;
  IF v_old.picture IS DISTINCT FROM p_picture OR v_old.beat IS DISTINCT FROM p_beat THEN
    INSERT INTO picture_desk_table (kind, key, picture, beat, set_by) VALUES (p_kind, v_key, p_picture, p_beat, v_uid);
  END IF;
  RETURN jsonb_build_object('status', 'Pictures.ok', 'was', jsonb_build_object('picture', v_old.picture, 'beat', v_old.beat));
EXCEPTION WHEN check_violation THEN RETURN '{"status": "Pictures.bad"}';
END $function$

