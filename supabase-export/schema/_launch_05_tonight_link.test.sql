SELECT set_config('request.jwt.claims', '{"role":"anon"}', false);
DO $t$
DECLARE g jsonb;
BEGIN
  g := tonight_public('fr', 'player2');
  ASSERT g->>'topic' = 'Histoire du Nigeria' AND (g->>'price')::int = 700 AND g->>'started' = 'false', 'tonight, signed out: ' || g::text;
  ASSERT g->'from'->>'name' = 'Player2', 'first name only: ' || g::text;
  ASSERT g::text NOT LIKE '%test.invalid%' AND NOT g ? 'pools_id', 'nothing private';
  ASSERT tonight_public('en', 'nobody')->>'from' IS NULL, 'an unknown sender is just left out';
  DELETE FROM scheduled_game_pool_table; DELETE FROM scheduled_game_table;
  ASSERT tonight_public('en')->>'status' = 'Games.none', 'no game tonight';
END $t$;
