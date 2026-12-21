-- _earn_01 PRECHECK: read-only.
SELECT md5(replace(pg_get_functiondef('public.pay_pool_quiz(uuid)'::regprocedure), chr(13), '')) IN ('b52b5c9a48edce99b9f613520e9d098d', '2b4ceb0265de861131070cc5b7ce5301') AS pay_pool_quiz_matches;
