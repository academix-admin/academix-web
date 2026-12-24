-- schema:   public
-- function: get_scheduled_game(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.get_scheduled_game(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE g record;
BEGIN
  SELECT sg.*, p.pools_status, p.pools_job, c.challenge_price, c.challenge_min_participants, c.challenge_question_count, t.topics_identity
    INTO g FROM scheduled_game_table sg
    LEFT JOIN pools_table p ON p.pools_id = sg.pools_id
    JOIN challenge_table c ON c.challenge_id = sg.challenge_id
    JOIN topics_table t ON t.topics_id = sg.topics_id
   WHERE sg.starts_at > now() - INTERVAL '30 minutes'
   ORDER BY sg.starts_at LIMIT 1;
  IF g IS NULL THEN RETURN jsonb_build_object('status', 'Games.none'); END IF;
  RETURN jsonb_build_object('status', 'Games.ok',
    'starts_at', g.starts_at, 'topics_id', g.topics_id, 'challenge_id', g.challenge_id, 'pools_id', g.pools_id,
    'topic', coalesce(g.topics_identity->>p_locale, g.topics_identity->>'default', g.topics_identity->>'en'),
    'price', g.challenge_price, 'min_players', g.challenge_min_participants, 'questions', g.challenge_question_count,
    'pool_status', g.pools_status,
    'open_pools_id', (SELECT p.pools_id FROM scheduled_game_pool_table sp JOIN pools_table p ON p.pools_id = sp.pools_id
                       WHERE sp.game_date = g.game_date AND p.pools_status = 'Pools.open' AND p.pools_job = 'PoolJob.waiting'
                       ORDER BY p.pools_created_at LIMIT 1), 'started', g.pools_job IS DISTINCT FROM 'PoolJob.waiting',
    'players', (SELECT count(*) FROM pools_members_table m JOIN scheduled_game_pool_table sp ON sp.pools_id = m.pools_id WHERE sp.game_date = g.game_date),
    'games', (SELECT count(*) FROM scheduled_game_pool_table sp WHERE sp.game_date = g.game_date),
    'joined', EXISTS (SELECT 1 FROM pools_members_table m JOIN scheduled_game_pool_table sp ON sp.pools_id = m.pools_id WHERE sp.game_date = g.game_date AND m.users_id = auth.uid()));
END $function$;
