-- One row, all true.
SELECT to_regclass('public.goal_table') IS NULL AND to_regclass('public.goal_done_table') IS NULL AS tables_free,
  NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('goals_mine', 'goal_collect', '_goals_now', '_goal_facts')) AS names_free,
  to_regprocedure('public._open_here(text, uuid, text)') IS NOT NULL AS open_is_live,
  (SELECT count(*) = 13 FROM information_schema.columns WHERE table_schema = 'public' AND (table_name, column_name) IN (('feed_seen_table','answered_at'),('feed_quiz_table','feed_topic'),('feed_quiz_table','likes'),('practice_round_table','finished_at'),('practice_round_table','questions'),
    ('share_attempt_table','share_attempt_done'),('share_quiz_table','share_quiz_plays'),('feed_mark_table','created_at'),('daily_streaks_table','streak_date'),('friend_table','friend_since'),('users_table','users_referred_id'),('hunt_find_table','found_at'),('pools_members_table','pools_members_category'))) AS columns_known;
