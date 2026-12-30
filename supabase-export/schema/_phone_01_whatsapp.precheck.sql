-- Read only. The three functions this replaces must match the mirror, and pg_net must keep its answers where phone_code_send looks.
SELECT (SELECT jsonb_object_agg(p.proname, md5(replace(pg_get_functiondef(p.oid), chr(13), ''))) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('_can_earn', '_first_game_offer', '_withdraw_hold_guard')) AS functions,
       (SELECT jsonb_agg(column_name ORDER BY column_name) FROM information_schema.columns WHERE table_schema = 'net' AND table_name = '_http_response') AS answers,
       to_regprocedure('extensions.gen_random_bytes(integer)') IS NOT NULL AND to_regprocedure('extensions.digest(text,text)') IS NOT NULL AS crypto,
       (SELECT jsonb_agg(jsonb_build_object('code', country_phone_code, 'digits', country_phone_digit)) FROM public.country_table WHERE country_visible) AS countries;
