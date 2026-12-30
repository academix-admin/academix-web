INSERT INTO auth.users (id) SELECT pg_temp.u(1) ON CONFLICT DO NOTHING;
DO $t$
DECLARE r jsonb; i int;
BEGIN
  FOR i IN 1..30 LOOP PERFORM story_ended('wrong-group', CASE WHEN i % 3 = 0 THEN 'thief' ELSE 'feast' END, true); END LOOP;
  r := story_ended('wrong-group', 'thief', false);
  ASSERT (r ->> 'n')::int = 10 AND (r ->> 'all')::int = 30, r::text;
  ASSERT story_ended('Wrong Group', 'x', true) ->> 'status' = 'Story.none' AND story_ended(NULL, NULL, true) ->> 'status' = 'Story.none', 'only plain names';
  INSERT INTO story_end_table SELECT 'junk-' || g, 'x', 0, 1 FROM generate_series(1, 2000) g;
  PERFORM story_ended('junk-9999', 'x', true);
  ASSERT NOT EXISTS (SELECT 1 FROM story_end_table WHERE story = 'junk-9999'), 'made-up names stop somewhere';
  ASSERT (story_ended('wrong-group', 'thief', true) ->> 'n')::int = 11, 'a real one still counts';
  ASSERT has_function_privilege('anon', 'story_ended(text, text, boolean)', 'execute') AND NOT has_table_privilege('anon', 'story_end_table', 'select'), 'the number only';
  INSERT INTO grow_link_table (slug, name, goes, made_by) VALUES ('s1', 'Story', '/story/wrong-group', pg_temp.u(1));
  BEGIN INSERT INTO grow_link_table (slug, name, goes, made_by) VALUES ('s2', 'Bad', '/story/../x', pg_temp.u(1)); ASSERT false, 'only our own pages'; EXCEPTION WHEN check_violation THEN NULL; END;
END $t$;
