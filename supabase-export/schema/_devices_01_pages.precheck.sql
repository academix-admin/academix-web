-- One row, both true: the names are free, and the tables have what the functions read.
SELECT NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('my_devices', 'end_unused_devices')) AS names_free,
  (SELECT count(*) FROM information_schema.columns WHERE (table_schema, table_name, column_name) IN (('auth', 'sessions', 'refreshed_at'), ('auth', 'sessions', 'updated_at'), ('auth', 'sessions', 'user_agent'), ('auth', 'sessions', 'ip'),
     ('public', 'session_devices', 'device_name'), ('public', 'session_devices', 'platform'), ('public', 'session_locks', 'session_id'), ('public', 'session_locks', 'user_id'))) = 8 AS columns_there;
