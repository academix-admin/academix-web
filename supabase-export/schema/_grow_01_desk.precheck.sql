-- Read only. The list of notification kinds must be the mirror's (the migration writes it again with one more), and none of the new names may exist.
SELECT (SELECT md5(pg_get_constraintdef(oid)) FROM pg_constraint WHERE conname = 'notification_table_kind_check') AS kinds,
       (SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'notification_table_kind_check') AS kinds_said,
       (SELECT count(*) FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relname LIKE 'grow\_%') AS tables_there,
       (SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND (proname LIKE 'grow\_%' AND proname <> 'growth_stats' OR proname LIKE '\_grow\_%')) AS functions_there,
       (SELECT count(*) FROM cron.job WHERE jobname = 'grow-round') AS jobs_there;
