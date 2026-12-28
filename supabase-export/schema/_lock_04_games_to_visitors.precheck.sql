-- One row, both true.
SELECT NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'pools_table' AND policyname = 'ax_visitors_rpc_only') AS name_free,
  (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.pools_table'::regclass) AS rules_on;
