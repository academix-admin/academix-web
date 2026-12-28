-- schema:   public
-- function: goals_mine(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.goals_mine(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v_today timestamp := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos'); r jsonb;
BEGIN
  IF v_me IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'Goals.sign_in'); END IF;
  SELECT jsonb_build_object('status', 'Goals.ok', 'now', now(), 'day_ends', (v_today + interval '1 day') AT TIME ZONE 'Africa/Lagos',
      'week_ends', (date_trunc('week', v_today) + interval '7 days') AT TIME ZONE 'Africa/Lagos',
      'stars', (SELECT coalesce(sum(stars), 0) FROM goal_done_table WHERE users_id = v_me),
      'goals', coalesce(jsonb_agg(jsonb_build_object('key', g.goal_key, 'kind', g.kind, 'steps', g.steps, 'stars', g.stars, 'go', g.go, 'have', g.have, 'reached', g.reached, 'got', g.got,
        'picture', CASE WHEN g.secret AND g.reached = 0 THEN 'secret' ELSE g.picture END, 'secret', g.secret AND g.reached = 0,
        'title', CASE WHEN g.secret AND g.reached = 0 THEN NULL ELSE coalesce(g.words->p_locale, g.words->'en')->>'title' END,
        'line', CASE WHEN g.secret AND g.reached = 0 THEN NULL ELSE coalesce(g.words->p_locale, g.words->'en')->>'line' END) ORDER BY g.rank), '[]'))
    INTO r FROM _goals_now(v_me) g;
  RETURN r;
END $function$

