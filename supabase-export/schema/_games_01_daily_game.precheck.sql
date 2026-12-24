SELECT md5(replace(pg_get_functiondef('public.update_pool_status(uuid,text,boolean)'::regprocedure), chr(13), '')) IN ('b8c443fb49be598acdfd65bd64be7927', 'af45eda6845d98839444397f6134ce9f')
   AND md5(replace(pg_get_functiondef('public.quiz_start_full_pool()'::regprocedure), chr(13), '')) IN ('6fbae439c5203bfaf0af1c79b73f19e3', '0f065deadeb40748390c88437d85f9af') AS both_match;
