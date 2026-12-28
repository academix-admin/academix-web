DO $t$
DECLARE i int; n int;
BEGIN
  IF (SELECT count(*) FROM mission_table WHERE mission_is_active) <> 4 OR (SELECT count(*) FROM achievements_table WHERE achievements_is_active) <> 4 THEN RAISE EXCEPTION 'not four of each'; END IF;
  IF (SELECT sum(reward_value) FROM mission_table JOIN reward_table USING (reward_id)) <> 500 OR (SELECT sum(reward_value) FROM achievements_table JOIN reward_table USING (reward_id)) <> 800 THEN RAISE EXCEPTION 'the sums'; END IF;
  FOR i IN 1..10 LOOP PERFORM apply_mission_progress(pg_temp.u(1), '{"types":["MissionType.first_quiz"]}'); PERFORM apply_achievements_progress(pg_temp.u(1), jsonb_build_object('types', '["AchievementType.first_top"]'::jsonb, 'rank_category', CASE WHEN i <= 5 THEN 'Position.top' ELSE 'Position.mid' END)); END LOOP;
  SELECT count(*) INTO n FROM mission_progress_table WHERE users_id = pg_temp.u(1) AND mission_progress_completed; IF n <> 2 THEN RAISE EXCEPTION 'after 10 games % missions done', n; END IF;
  SELECT count(*) INTO n FROM achievements_progress_table WHERE users_id = pg_temp.u(1) AND achievements_progress_completed; IF n <> 2 THEN RAISE EXCEPTION 'after 5 top finishes % done', n; END IF;
END $t$;
