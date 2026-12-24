SELECT md5(replace(pg_get_functiondef('public.update_pool_status(uuid,text,boolean)'::regprocedure), chr(13), '')) IN ('2bc9fa5de071a09f7727f85fbeaf1ab3', '6921b78f376f68782c50e30da9d51f2f')
   AND md5(replace(pg_get_functiondef('public.quiz_start_full_pool()'::regprocedure), chr(13), '')) IN ('b984bc8cd26f73f3e9c83f9b89e9c4da', 'e0c1d9d352e55407d1e005235d399fbe')
   AND md5(replace(pg_get_functiondef('public.create_or_join_public_quiz_pool(uuid,uuid,uuid,text,text,text,text,uuid,text)'::regprocedure), chr(13), '')) IN ('023116bf2a2e7a6b87b3170e908229ae', '2fd5ea91998100c9ff9914db3ab48e95')
   AND md5(replace(pg_get_functiondef('public.fetch_public_quizzes(text,text,integer,jsonb,text)'::regprocedure), chr(13), '')) IN ('3659a9ff16f779405e597def9f2bcfd6', '2222cb0d7db37124badc7165c9af3372')
   AND md5(replace(pg_get_functiondef('public.get_scheduled_game(text)'::regprocedure), chr(13), '')) IN ('028ad3ac239afa278ac6db9316adaae4', 'd01e3a327c73f40d7cbca4f73bba9608') AS all_match;
