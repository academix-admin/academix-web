DO $t$
DECLARE r jsonb; before numeric; after numeric; k text;
BEGIN
  FOREACH k IN ARRAY ARRAY['income_map', 'credit_pot_split'] LOOP
    ASSERT (SELECT sum(v::numeric) FROM platform_config_table, jsonb_each_text(config_value::jsonb) e(n, v) WHERE config_key = k) = 1, k || ' adds up to the whole';
  END LOOP;
  SELECT coalesce(balance, 0) INTO before FROM credit_pot_table WHERE pot = 'promo';
  PERFORM _treasury_fill(1000, 'test', NULL, 'test');
  SELECT balance INTO after FROM credit_pot_table WHERE pot = 'promo';
  ASSERT round(after - coalesce(before, 0)) = 56, 'promo gets 5.6% of what is kept: ' || (after - coalesce(before, 0));
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true);
  r := treasury_fund(36000, 'owner', 'First games', 'promo');
  ASSERT r->>'status' = 'Treasury.ok', r::text;
  PERFORM pg_temp.as_user(1);
  r := first_game_offer();
  ASSERT r->>'status' = 'First.ok', 'a new player is offered it: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM challenge_table c JOIN platform_config_table p ON p.config_key = 'scheduled_game_challenge' AND p.config_value = c.challenge_identity->>'en'
                  WHERE c.challenge_visible AND c.challenge_price = 200), 'the daily game is STARTER, at 200';
END $t$;
