SELECT to_regclass('public.ad_account_table') IS NULL
   AND to_regprocedure('public._share_debit(uuid,numeric)') IS NOT NULL
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('ddd194e6b996eeeb3d5dfae9fb1962f6', 'd172b9b409f0bd630bf7b0d5210c47d2')) FROM pg_proc p WHERE p.proname = 'advert_next' AND p.pronamespace = 'public'::regnamespace)
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('4e6eb7c48aee7ad1aa91b514b5fe5d17', '49121a650fb315058074c43473920aff')) FROM pg_proc p WHERE p.proname = 'advert_complete' AND p.pronamespace = 'public'::regnamespace)
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('67570a9ac6ab1dd6d21fc81cb8e03ebb', '61d90b154a3f4aa548149bc07f6534f6')) FROM pg_proc p WHERE p.proname = 'advert_click' AND p.pronamespace = 'public'::regnamespace)
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('c2635adbaf3aa0de2c6138232de5d95b', '2312d94b7b02abd0ab514d57b97080dd')) FROM pg_proc p WHERE p.proname = 'advert_campaigns_admin' AND p.pronamespace = 'public'::regnamespace) AS ready;
