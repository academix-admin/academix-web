-- schema:   public
-- function: hunts_admin()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.hunts_admin()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Hunt.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Hunt.ok', 'hunts', coalesce((SELECT jsonb_agg(to_jsonb(h) || jsonb_build_object(
      'codes', (SELECT coalesce(jsonb_agg(jsonb_build_object('hint', k.hint, 'reward', k.reward, 'max_finds', k.max_finds, 'finds', k.finds) ORDER BY k.created_at), '[]'::jsonb)
                FROM hunt_code_table k WHERE k.hunt_id = h.hunt_id),
      'players', (SELECT count(DISTINCT f.users_id) FROM hunt_find_table f JOIN hunt_code_table k ON k.hunt_code_id = f.hunt_code_id WHERE k.hunt_id = h.hunt_id)) ORDER BY h.created_at DESC)
    FROM hunt_table h), '[]'::jsonb));
END $function$;
