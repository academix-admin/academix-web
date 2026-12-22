SELECT md5(replace(pg_get_functiondef('public.complete_pool_quiz(uuid)'::regprocedure), chr(13), '')) IN ('c21525dd1708ca722de569614d4a8254', '3d279bac39679599ca9faa4427a40486') AS matches;
SELECT to_regclass('public.prize_hold_table') IS NULL AS table_is_new, NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'integrity-release-overdue') AS job_is_new;
