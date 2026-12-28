-- Turns the first game off again, with the splits as they were. Credit already given stays usable until it expires.
BEGIN;
UPDATE platform_config_table SET config_value = 'off' WHERE config_key = 'first_game';
UPDATE platform_config_table SET config_value = 'MINI' WHERE config_key = 'scheduled_game_challenge';
UPDATE challenge_table SET challenge_visible = false WHERE users_id IS NULL AND challenge_key = 'STARTER';
UPDATE platform_config_table SET config_value = '{"rewards":0.20,"salaries":0.20,"servers":0.12,"operations":0.10,"tax":0.10,"reserve":0.10,"ceo":0.10,"growth":0.08}' WHERE config_key = 'income_map';
UPDATE platform_config_table SET config_value = '{"streak":0.20,"mission":0.30,"achievement":0.30,"level":0.08,"invite":0.06,"report":0.03,"promo":0.03}' WHERE config_key = 'credit_pot_split';
COMMIT;
