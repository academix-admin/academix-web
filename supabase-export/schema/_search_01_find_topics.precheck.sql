-- Each must be true: the functions are the ones this was written against, and none has the new arguments yet.
SELECT p.oid::regprocedure::text AS fn, md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('14ffd5a89970462efbac64673bd1eee8', 'b64a933dfa39b56184199ff3f395b3b6', '3e0bb9cff4fb1601ffb66b82bc68fec4') AS as_expected
FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('fetch_topics', 'fetch_questions', 'practice_public_topics');
