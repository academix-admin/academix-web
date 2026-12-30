SELECT p.proname, md5(replace(pg_get_functiondef(p.oid), chr(13), '')) AS md5 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('grow_link_save') ORDER BY 1;
SELECT conname, pg_get_constraintdef(oid) FROM pg_constraint WHERE conname = 'grow_link_table_goes_check';
