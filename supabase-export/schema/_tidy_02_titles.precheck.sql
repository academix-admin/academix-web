SELECT p.proname, md5(replace(pg_get_functiondef(p.oid), chr(13), '')) AS md5 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('_feed_fill', '_feed_title') ORDER BY 1;
