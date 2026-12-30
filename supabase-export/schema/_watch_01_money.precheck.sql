-- Read only. The list of notices must be the mirror's, none of the new names may exist, and the rules this check copies must be the live ones.
SELECT (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'notification_table_kind_check') AS kinds,
       (SELECT count(*) FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relname IN ('money_watch_table', 'money_watch_run_table', 'backup_run_table')) AS tables_there,
       (SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('_money_found', '_money_watch', '_backup_done', 'money_watch_desk', 'money_watch_known')) AS functions_there,
       (SELECT md5(prosrc) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'update_user_balance') AS balance_rules,
       (SELECT count(*) FROM transaction_table) AS payments, to_regclass('cron.job_run_details') IS NOT NULL AS job_log;
