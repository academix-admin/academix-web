-- one_each: exactly the two this copies from; then what they pay and for how many hours, and what the pots hold.
SELECT (SELECT count(*) FROM mission_table) = 1 AND (SELECT count(*) FROM achievements_table) = 1 AS one_each,
  (SELECT jsonb_agg(jsonb_build_object('type', reward_type, 'pays', reward_value, 'hours', reward_expires_hour, 'limit', reward_limit)) FROM reward_table) AS rewards,
  (SELECT jsonb_object_agg(pot, balance) FROM credit_pot_table) AS pots,
  (SELECT array_agg(conname || ': ' || pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid IN ('mission_table'::regclass, 'achievements_table'::regclass, 'reward_table'::regclass) AND contype IN ('u', 'c')) AS rules,
  (SELECT achievements_title FROM achievements_table) AS title_now, (SELECT achievements_description FROM achievements_table) AS line_now;
