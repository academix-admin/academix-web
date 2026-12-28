-- One row, all true: the names are free, the two rules are the ones we know, and _feed_put is the version in our copy.
SELECT to_regclass('public.picture_desk_table') IS NULL AND NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('_feed_free_scene', 'picture_desk_public', 'picture_desk', 'picture_desk_set')) AS names_free,
  (SELECT count(*) FROM pg_constraint WHERE conrelid = 'public.feed_quiz_table'::regclass AND conname IN ('feed_quiz_table_scene_check', 'feed_quiz_table_beat_check') AND pg_get_constraintdef(oid) ~ '\^\[a-z\]\{2,20\}\$') = 2 AS rules_known,
  (SELECT md5(replace(prosrc, E'\r', '')) FROM pg_proc WHERE oid = 'public._feed_put(uuid,uuid,text,text,text,text,text)'::regprocedure) = 'f603a40176de8f65ff0ab124b51d2511' AS feed_put_known,
  (SELECT count(*) FROM public.feed_quiz_table) AS quizzes;
