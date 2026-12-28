-- schema:   public
-- function: goal_collect(p_key text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.goal_collect(p_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v_add int; v_keys jsonb;
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Goals.sign_in'); END IF;
  WITH put AS (
    INSERT INTO goal_done_table (users_id, goal_key, period, tier, stars)
    SELECT v_me, g.goal_key, g.period, t, g.stars[t] FROM _goals_now(v_me) g, generate_series(g.got + 1, g.reached) t WHERE p_key IS NULL OR g.goal_key = p_key
    ON CONFLICT DO NOTHING RETURNING goal_key, stars)
  SELECT coalesce(sum(stars), 0), coalesce(jsonb_agg(DISTINCT goal_key), '[]') INTO v_add, v_keys FROM put;
  RETURN jsonb_build_object('status', CASE WHEN v_add > 0 THEN 'Goals.ok' ELSE 'Goals.nothing' END, 'added', v_add, 'keys', v_keys,
    'stars', (SELECT coalesce(sum(stars), 0) FROM goal_done_table WHERE users_id = v_me));
END $function$

