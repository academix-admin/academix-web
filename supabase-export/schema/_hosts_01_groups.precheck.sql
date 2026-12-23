SELECT md5(replace(pg_get_functiondef('public.share_create_quiz(text,jsonb,integer)'::regprocedure), chr(13), '')) IN ('f30344c9a9f3d83a6b66961722c6638b', 'c7aba1085d490389043b780ed7033b06') AS create_matches;
SELECT md5(replace(pg_get_functiondef('public.share_start(text,text)'::regprocedure), chr(13), '')) IN ('a0092866553a1a2ecaebc8b65313e0b5', '3b696e49c3c159f27b8c41d160b0f2ca') AS start_matches;
SELECT to_regclass('public.share_group_table') IS NULL AS not_yet, has_function_privilege('authenticated', 'public.share_create_quiz(text,jsonb,integer)', 'execute') AS create_granted;
