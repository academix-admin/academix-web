-- Turns the first game on (needs _launch_07). Settings only: put money in the promo pot first (_launch_README.md).
-- The two splits move the 8% kept for growth into the credit pots that bring players (promo and invite); every other
-- envelope keeps its share. ACADEMIX_PLAN X.3 has the reasons.
BEGIN;
UPDATE challenge_table SET challenge_visible = true WHERE users_id IS NULL AND challenge_key = 'STARTER';
UPDATE platform_config_table SET config_value = 'STARTER' WHERE config_key = 'scheduled_game_challenge';
UPDATE platform_config_table SET config_value = '{"rewards":0.28,"salaries":0.20,"servers":0.12,"operations":0.10,"tax":0.10,"reserve":0.10,"ceo":0.10,"growth":0}' WHERE config_key = 'income_map';
UPDATE platform_config_table SET config_value = '{"streak":0.143,"mission":0.214,"achievement":0.214,"level":0.057,"invite":0.150,"report":0.022,"promo":0.200}' WHERE config_key = 'credit_pot_split';
UPDATE platform_config_table SET config_value = 'on' WHERE config_key = 'first_game';
COMMIT;
