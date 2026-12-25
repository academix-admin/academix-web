-- schema:   public
-- function: hunt_list()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.hunt_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Hunt.not_signed_in'); END IF;
  RETURN jsonb_build_object('status', 'Hunt.ok', 'can_earn', public._can_earn(v_user), 'hunts', coalesce((SELECT jsonb_agg(jsonb_build_object(
      'hunt_id', h.hunt_id, 'title', h.title, 'description', h.description, 'sponsor', h.sponsor, 'image_url', h.image_url, 'ends_at', h.ends_at,
      'open', h.budget - h.spent > 0,
      'codes', (SELECT jsonb_agg(jsonb_build_object('hint', k.hint, 'reward', k.reward, 'found', EXISTS (SELECT 1 FROM hunt_find_table f WHERE f.hunt_code_id = k.hunt_code_id AND f.users_id = v_user),
                  'left', GREATEST(k.max_finds - k.finds, 0)) ORDER BY k.created_at) FROM hunt_code_table k WHERE k.hunt_id = h.hunt_id),
      'found', (SELECT count(*) FROM hunt_find_table f JOIN hunt_code_table k ON k.hunt_code_id = f.hunt_code_id WHERE k.hunt_id = h.hunt_id AND f.users_id = v_user),
      'total', (SELECT count(*) FROM hunt_code_table k WHERE k.hunt_id = h.hunt_id)) ORDER BY h.ends_at NULLS LAST, h.created_at DESC)
    FROM hunt_table h WHERE h.status = 'live' AND h.starts_at <= now() AND (h.ends_at IS NULL OR h.ends_at > now())), '[]'::jsonb));
END $function$

