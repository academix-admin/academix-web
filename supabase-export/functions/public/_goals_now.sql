-- schema:   public
-- function: _goals_now(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._goals_now(p_user uuid)
 RETURNS TABLE(goal_key text, kind text, rank smallint, period date, steps integer[], stars integer[], picture text, go text, secret boolean, words jsonb, have integer, reached integer, got integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
DECLARE v_day date := (now() AT TIME ZONE 'Africa/Lagos')::date; v_week date := date_trunc('week', now() AT TIME ZONE 'Africa/Lagos')::date; v_once date := '2000-01-01';
  f_ever jsonb := _goal_facts(p_user, NULL); f_day jsonb := _goal_facts(p_user, v_day::timestamp AT TIME ZONE 'Africa/Lagos'); f_week jsonb := _goal_facts(p_user, v_week::timestamp AT TIME ZONE 'Africa/Lagos');
  v_games boolean := _share_is_adult(p_user) AND _open_here('Features.quiz_taking', p_user, (SELECT lower(c.country_two_iso_code) FROM users_table u JOIN country_table c USING (country_id) WHERE u.users_id = p_user));
BEGIN
  RETURN QUERY
  WITH turn AS (   -- its place in its line, so a line gives a different one each day and never the same two days running
    SELECT g.*, row_number() OVER (PARTITION BY g.kind, g.slot ORDER BY g.rank) - 1 AS i, count(*) OVER (PARTITION BY g.kind, g.slot) AS n FROM goal_table g WHERE g.active),
  live AS (
    SELECT t.*, CASE t.kind WHEN 'day' THEN v_day WHEN 'week' THEN v_week ELSE v_once END AS per,
           coalesce((CASE t.kind WHEN 'day' THEN f_day WHEN 'week' THEN f_week ELSE f_ever END ->> t.fact)::int, 0) AS had
      FROM turn t WHERE t.kind IN ('start', 'badge') OR (t.kind = 'day' AND (v_day - DATE '2026-01-01') % t.n = t.i) OR (t.kind = 'week' AND ((v_week - DATE '2025-12-29') / 7) % t.n = t.i)),
  counted AS (
    SELECT l.*, CASE WHEN l.fact = 'all' THEN (SELECT count(*)::int FROM live o WHERE o.kind = l.kind AND o.fact <> 'all' AND o.had >= o.steps[1]) ELSE l.had END AS h FROM live l),
  -- What was collected stays collected, even if the count falls (a like taken back, a friend gone).
  done AS (SELECT c.*, coalesce((SELECT max(d.tier)::int FROM goal_done_table d WHERE d.users_id = p_user AND d.period = c.per AND d.goal_key = c.goal_key), 0) AS g FROM counted c)
  SELECT d.goal_key, d.kind, d.rank, d.per, d.steps, d.stars, d.picture, d.go, d.secret, d.words, d.h,
         greatest(d.g, (SELECT count(*)::int FROM unnest(d.steps) s WHERE d.h >= s)), d.g
    FROM done d WHERE NOT d.needs_games OR v_games OR d.h > 0 ORDER BY d.rank;
END $function$

