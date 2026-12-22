SELECT 'gamify_pool_quiz' AS fn, md5(replace(pg_get_functiondef('public.gamify_pool_quiz(uuid,text)'::regprocedure), chr(13), '')) IN ('f6bf83fe7c113a19cb8b2a7d50866dc2', 'aea42b5c60cad977af6df8768cd103ca') AS matches;
SELECT 'get_user_engagement' AS fn, md5(replace(pg_get_functiondef('public.get_user_engagement(text)'::regprocedure), chr(13), '')) IN ('8048bb66f2ad836706dddbadb8dcc2f1', '7677a3143103f4bdecb7e33d89018b74') AS matches;
SELECT 'get_user_streaks' AS fn, md5(replace(pg_get_functiondef('public.get_user_streaks(text)'::regprocedure), chr(13), '')) IN ('25b80a2ed7cb794f14f9d88ab9cfb51b', 'f2866345312c2338e7aad82bfb5c4672') AS matches;
SELECT to_regclass('public.level_credit_table') IS NULL AS table_is_new, to_regprocedure('public.apply_level_credit(uuid)') IS NULL AS fn_is_new;
