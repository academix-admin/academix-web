-- Expect 3 rows, ready true on each: the live function is the one this was written from.
SELECT proname, md5(replace(prosrc, E'\r', '')) = CASE proname WHEN 'share_start' THEN '2e75a4d085445d414ac202e230ea307b' WHEN 'claim_user_streaks' THEN 'e47b7df3022e831e4c3d8f4618df1b37' WHEN 'get_user_streaks' THEN 'd7fa67bd1350e6f03e6af5e8e49c8643' END AS ready
  FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('share_start', 'claim_user_streaks', 'get_user_streaks') ORDER BY 1;
