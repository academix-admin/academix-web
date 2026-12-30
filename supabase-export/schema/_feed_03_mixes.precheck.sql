-- The functions must still be what the mirror holds, and how much there is to build from.
SELECT p.proname, md5(replace(pg_get_functiondef(p.oid), chr(13), '')) AS md5 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('_feed_quiz_json', 'feed_public', 'share_start', 'feed_post_official') ORDER BY 1;
