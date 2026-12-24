SELECT to_regclass('public.credit_lock_table') IS NOT NULL
   AND to_regclass('public.credit_pot_table') IS NULL
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('d52dca2a7bc4dcbf045c94f17e8bbf60', 'd04912aee8f7e08b510ba228bb14105c')) FROM pg_proc p WHERE p.proname = 'handle_user_payment' AND p.pronamespace = 'public'::regnamespace)
   AND md5(replace(pg_get_functiondef('public.get_user_balance(text)'::regprocedure), chr(13), '')) IN ('5bcc79ec100b38fe734760b344fd1192', '8b6ebae8185ec1102d164ab4ed696bb9')
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('cca5a20c24f7abbfef775b0327fe3725', '04101cf1063912957d6a036437267de0')) FROM pg_proc p WHERE p.proname = 'reward_user' AND p.pronamespace = 'public'::regnamespace)
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('8ae40fb190a12aa6979813438d5867d1', 'b9aa87c3a1f28897ac0e3d4e53cd3e38')) FROM pg_proc p WHERE p.proname = 'claim_user_streaks' AND p.pronamespace = 'public'::regnamespace)
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('55a501c1a1d7d5afb03ad7ae3dc9ef31', '9a8f6d846378381de02bc337730b965c')) FROM pg_proc p WHERE p.proname = '_play_credit' AND p.pronamespace = 'public'::regnamespace)
   AND (SELECT bool_or(md5(replace(pg_get_functiondef(p.oid), chr(13), '')) IN ('589fe526e39b8537c1c37c0fff8351c3', '6dac3562332eef83910fab1576ceb93f')) FROM pg_proc p WHERE p.proname = '_invite_credit' AND p.pronamespace = 'public'::regnamespace)
   AND md5(replace(pg_get_functiondef('public.apply_level_credit(uuid)'::regprocedure), chr(13), '')) IN ('b934a66f9a581453d934b8d8acc29af8', '20cab7db50f69bce27c67a9a5cb275aa')
   AND md5(replace(pg_get_functiondef('public._treasury_on_credit()'::regprocedure), chr(13), '')) IN ('b1bbc71acbc122861118b4b8aa28c216', '9860d7660665d4afc1042fc81c454358')
   AND md5(replace(pg_get_functiondef('public._treasury_on_settle()'::regprocedure), chr(13), '')) IN ('f411b33efa922ab8fc84eb8625186d8a', '6667f778c66cceb0fe6dd86699566fc9')
   AND md5(replace(pg_get_functiondef('public._treasury_expire()'::regprocedure), chr(13), '')) IN ('f2bede76677da5c9721cce787fb85da3', 'c53bc069705c377992eafc20aa4b76c4')
   AND md5(replace(pg_get_functiondef('public.treasury_fund(numeric,text,text)'::regprocedure), chr(13), '')) IN ('40d200c2524d594e31ded109e2071ac2', '994c46a152e735a59d414784919c3b0b')
   AND md5(replace(pg_get_functiondef('public.treasury_overview(integer)'::regprocedure), chr(13), '')) IN ('6850ef9dd34b59c8f793ca3c20ad02f3', 'ad5a2fe3c798c071eb6cfcfc867dc718') AS ready;
