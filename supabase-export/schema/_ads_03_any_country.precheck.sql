-- Read only. Must match the mirror's advert_my_save.
SELECT md5(replace(pg_get_functiondef('public.advert_my_save(jsonb)'::regprocedure), chr(13), '')) AS live;
