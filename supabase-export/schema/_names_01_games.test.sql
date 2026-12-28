DO $t$
DECLARE r jsonb;
BEGIN
  IF (SELECT challenge_identity->>'en' FROM challenge_table WHERE challenge_key = 'MINI') <> 'Clash' THEN RAISE EXCEPTION 'MINI is not Clash'; END IF;
  IF (SELECT challenge_identity->>'fr' FROM challenge_table WHERE challenge_key = 'A-3') <> 'Duel éclair' THEN RAISE EXCEPTION 'A-3 has no French name'; END IF;
  IF EXISTS (SELECT 1 FROM challenge_table WHERE users_id IS NULL AND challenge_identity->>'en' = challenge_key) THEN RAISE EXCEPTION 'an old name is left'; END IF;
  -- The nightly game still finds its type by the setting that says MINI.
  INSERT INTO platform_config_table (config_key, config_value, config_note) VALUES ('scheduled_games', 'on', ''), ('scheduled_game_challenge', 'MINI', '') ON CONFLICT (config_key) DO UPDATE SET config_value = excluded.config_value;
  r := schedule_daily_game((current_date + 3));
  IF r->>'status' = 'Games.no_challenge' THEN RAISE EXCEPTION 'the nightly game lost its type: %', r; END IF;
  UPDATE platform_config_table SET config_value = 'NOT A GAME' WHERE config_key = 'scheduled_game_challenge';
  r := schedule_daily_game((current_date + 4));
  IF r->>'status' <> 'Games.no_challenge' THEN RAISE EXCEPTION 'an unknown type was accepted: %', r; END IF;
END $t$;
