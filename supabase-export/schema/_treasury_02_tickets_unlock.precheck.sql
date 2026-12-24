SELECT to_regclass('public.credit_treasury_table') IS NOT NULL
   AND to_regclass('public.credit_lock_table') IS NULL
   AND md5(replace(pg_get_functiondef('public._treasury_on_credit()'::regprocedure), chr(13), '')) IN ('b8955a6c67d0308cd1c0384897d880a1', '815a7ee19aece8d8d7f09192c1dcf1e0')
   AND md5(replace(pg_get_functiondef('public._treasury_on_settle()'::regprocedure), chr(13), '')) IN ('fcd3dffecf5f798395fb611177e82d08', '64005f47923bcd5a7c808cbecad64ee4')
   AND md5(replace(pg_get_functiondef('public._treasury_expire()'::regprocedure), chr(13), '')) IN ('501de72995facc2f8479fd8a3b638ffd', 'e80467f1db5006c6e4fe3f46f8ff1fc2')
   AND md5(replace(pg_get_functiondef('public._treasury_release_waiting()'::regprocedure), chr(13), '')) IN ('708d25955b10229cbca99d005cc0ac1d', '2d08c504e1bcb9b223216916a5979c73')
   AND md5(replace(pg_get_functiondef('public.treasury_fund(numeric,text,text)'::regprocedure), chr(13), '')) IN ('c62242dec331e8fedd49cd815a46e5fd', '9b4e712c0f8da7099f6e1532c169f4a5')
   AND md5(replace(pg_get_functiondef('public.treasury_overview(integer)'::regprocedure), chr(13), '')) IN ('079c6b068111f947deb577e39032af36', '7ea45b374c436420144d48d1d6ddb913')
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('a4acb0334ea575d3ed234f3faefffedb', 'd36200d9dbafb22c535e5f2a1677f57c')) FROM pg_proc p WHERE p.proname = 'reward_user' AND p.pronamespace = 'public'::regnamespace)
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('0e6cc06a7de9a9c86672ff87cce2b3b7', '72aeeaec47847f848120ee29f4d22ad3')) FROM pg_proc p WHERE p.proname = 'handle_user_payment' AND p.pronamespace = 'public'::regnamespace)
   AND md5(replace(pg_get_functiondef('public.get_user_balance(text)'::regprocedure), chr(13), '')) IN ('55c203c40dd34fc91b46b1b76185151c', 'd8ab5a1f9cb2fc7ff0e6b83df4917657') AS ready;
