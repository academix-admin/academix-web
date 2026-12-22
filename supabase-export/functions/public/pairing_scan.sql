-- schema:   public
-- function: pairing_scan()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.pairing_scan()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE n int;
BEGIN
  WITH duels AS (
    SELECT p.pools_id,
           min(m.users_id::text)::uuid AS a, max(m.users_id::text)::uuid AS b,
           (array_agg(m.users_id ORDER BY m.pools_members_rank))[1] AS winner
    FROM pools_table p
    JOIN challenge_table ct ON ct.challenge_id = p.challenge_id
    JOIN game_mode_table gm ON gm.game_mode_id = ct.game_mode_id AND gm.game_mode_checker = 'GameMode.1v1'
    JOIN pools_members_table m ON m.pools_id = p.pools_id
    WHERE p.pools_completed_at IS NOT NULL AND p.pools_completed_at::timestamptz > now() - INTERVAL '7 days'
    GROUP BY p.pools_id HAVING count(*) = 2
  ), pairs AS (
    SELECT a, b, count(*) AS games, count(*) FILTER (WHERE winner = a) AS a_wins, count(*) FILTER (WHERE winner = b) AS b_wins
    FROM duels GROUP BY a, b
  )
  INSERT INTO pairing_flag_table (user_a, user_b, window_end, games, a_wins, b_wins)
  SELECT a, b, CURRENT_DATE, games, a_wins, b_wins FROM pairs
  WHERE games >= 3 AND GREATEST(a_wins, b_wins) >= 0.8 * games
  ON CONFLICT (user_a, user_b, window_end) DO UPDATE SET games = EXCLUDED.games, a_wins = EXCLUDED.a_wins, b_wins = EXCLUDED.b_wins;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END;
$function$;
