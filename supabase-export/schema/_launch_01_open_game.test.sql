SELECT pg_temp.as_user(1);
DO $t$
DECLARE g jsonb;
BEGIN
  g := get_quiz_pool('en', '00000000-0000-0000-0000-0000000000b1');
  ASSERT g->'pools_details'->>'pools_id' = '00000000-0000-0000-0000-0000000000b1', 'the open game is found by its id: ' || coalesce(g::text, 'null');
  ASSERT g->>'topics_identity' = 'Nigerian History', 'the topic reads in the language asked for';
  ASSERT (g->'pools_details'->'challenge_details'->>'challenge_price')::int = 700, 'with its price';
  ASSERT get_quiz_pool('en', '00000000-0000-0000-0000-0000000000b2') IS NULL, 'a private game does not open by its id';
  ASSERT get_quiz_pool('en', gen_random_uuid()) IS NULL, 'an unknown id is nothing';
  UPDATE pools_table SET pools_status = 'Pools.closed' WHERE pools_id = '00000000-0000-0000-0000-0000000000b1';
  ASSERT get_quiz_pool('en', '00000000-0000-0000-0000-0000000000b1') IS NULL, 'a closed game is gone';
  ASSERT NOT has_function_privilege('anon', 'public.get_quiz_pool(text,uuid)', 'EXECUTE'), 'signed-out callers cannot ask';
END $t$;
