SELECT md5(replace(pg_get_functiondef('public.quiz_next_question(text,uuid)'::regprocedure), chr(13), '')) IN ('d51e498157ec4af27f6b322afa3b6a10', 'd0515a40500ef5c8346d22ef5d97be22') AS matches;
