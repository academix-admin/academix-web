SELECT md5(replace(pg_get_functiondef('public._integrity_score(uuid,uuid)'::regprocedure), chr(13), '')) IN ('e402dcdde2fb1e57d358eaadc3eda2b4', '6d66784939b584e86c9375eaf0b1bf17') AS score_matches;
SELECT md5(replace(pg_get_functiondef('public.integrity_holds(text)'::regprocedure), chr(13), '')) IN ('a8a36a17ef5607446fc9d3cb3fdfaaeb', '1672da815698d84b9f7bd5d77b549574') AS holds_matches;
SELECT to_regclass('public.play_grant_table') IS NULL AS new_tables, NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'pairing-scan') AS job_is_new;
