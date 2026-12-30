SELECT count(*) AS already FROM pg_class WHERE relname IN ('reel_table', 'reel_post_table', 'reel_setting_table'); SELECT id FROM storage.buckets WHERE id = 'reels';
