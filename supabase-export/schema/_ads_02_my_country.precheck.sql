SELECT md5(replace(pg_get_functiondef('public.advert_my_save(jsonb)'::regprocedure), chr(13), '')) IN ('a1fa314418e87d0549d30f5828abbce3', 'e78cfa2a211f5827d575396af3225e54') AS ready;
