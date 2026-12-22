-- _quiz_03 PRECHECK: read-only.
-- 1. submit_question_tracker must match the mirror (false: stop).
SELECT md5(replace(pg_get_functiondef('public.submit_question_tracker(text,jsonb)'::regprocedure), chr(13), '')) IN ('e32ad3098ca62d21a7e8da56e5483b99', '17037d87dc3ad5868f6e982a0349e152') AS matches;
-- 2. Nothing of _quiz_03 exists yet.
SELECT to_regclass('public.pools_question_serve_table') AS serve_table,
       to_regprocedure('public.quiz_next_question(text,uuid)') AS next_fn,
       (SELECT count(*) FROM information_schema.columns WHERE table_name = 'pools_table' AND column_name = 'pools_members_count') AS count_column;
-- 3. Triggers on pools_table (the backfill updates open, sealed and active pools once).
SELECT tgname, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = 'public.pools_table'::regclass AND NOT tgisinternal;
