-- A small, made-up world: four players, one topic with 12 paid questions, one 6-player challenge, tonight's game.
-- Used only by run.mjs, in memory. Nothing here is a real person.
SET session_replication_role = replica;
INSERT INTO public.roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a1', 'Roles.student', '{"en":"Student"}', 1);
INSERT INTO public.country_table (country_id, country_phone_digit, country_phone_code, country_two_iso_code, country_three_iso_code, country_identity) VALUES ('00000000-0000-0000-0000-0000000000c1', 10, '234', 'NG', 'NGA', '{"en":"Nigeria"}');
INSERT INTO public.users_table (users_id, users_username, users_names, users_email, users_dob, users_sex, roles_id, country_id, language_id, users_phone, users_login_type)
SELECT ('00000000-0000-0000-0000-00000000000' || i)::uuid, 'player' || i, 'Player' || i || ' Test', 'p' || i || '@test.invalid', '1995-01-01', 'Gender.male', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000c1', gen_random_uuid(), '+23480000000' || i, 'UserLoginType.email' FROM generate_series(1, 4) i;
INSERT INTO public.game_mode_table (game_mode_id, game_mode_identity, game_mode_checker) VALUES ('00000000-0000-0000-0000-0000000000d1', '{"en":"Classic"}', 'GameMode.classic');
INSERT INTO public.challenge_table (challenge_id, challenge_min_participants, challenge_max_participants, challenge_points, challenge_price, challenge_top_share, challenge_mid_share, challenge_bot_share, challenge_question_count, challenge_identity, challenge_rank, game_mode_id)
VALUES ('00000000-0000-0000-0000-0000000000e1', 6, 30, 10, 700, 50, 30, 20, 10, '{"en":"MINI"}', 1, '00000000-0000-0000-0000-0000000000d1'),
       ('00000000-0000-0000-0000-0000000000e2', 2, 2, 10, 300, 100, 0, 0, 10, '{"en":"A-3"}', 2, '00000000-0000-0000-0000-0000000000d1');
INSERT INTO public.topics_table (topics_id, topic_category_id, topics_identity, topics_visible, approval_status, topics_created_by, country_control, language_control, age_control, gender_control)
VALUES ('00000000-0000-0000-0000-0000000000f1', gen_random_uuid(), '{"en":"Nigerian History","fr":"Histoire du Nigeria"}', true, '{"en":"Approval.approved"}', '{"en":"00000000-0000-0000-0000-000000000004"}',
  '{"en":{"ng":{"value":true}}}', '{"en":{"en":{"value":true}}}', (SELECT jsonb_build_object('en', jsonb_object_agg(a::text, '{"value":true}'::jsonb)) FROM generate_series(10, 90) a), '{"en":{"m":{"value":true},"f":{"value":true}}}');
-- Their own sort numbers: a machine whose clock ticks once a millisecond made two alike (_tsid_01).
INSERT INTO public.questions_table (sort_created_id, sort_updated_id, topics_id, question_time_id, question_type_id, topic_category_id, questions_identity, questions_visible, questions_bank, approval_status, questions_created_by, questions_reviewed_by, country_control, language_control, age_control, gender_control)
SELECT 'seed' || i, 'seed' || i, t.topics_id, gen_random_uuid(), gen_random_uuid(), t.topic_category_id, jsonb_build_object('en', 'Question ' || i), true, 'paid', '{"en":"Approval.approved"}', '{"en":"00000000-0000-0000-0000-000000000004"}', '{"en":"00000000-0000-0000-0000-000000000004"}', t.country_control, t.language_control, t.age_control, t.gender_control
  FROM public.topics_table t, generate_series(1, 12) i;
INSERT INTO public.pools_table (pools_id, topics_id, challenge_id, pools_starting_at, pools_status, pools_job)
VALUES ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e1', (now() + interval '14 minutes')::text, 'Pools.open', 'PoolJob.waiting'),
       ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e2', NULL, 'Pools.open', NULL);
UPDATE public.pools_table SET pools_auth = 'PoolAuth.private' WHERE pools_id = '00000000-0000-0000-0000-0000000000b2';
INSERT INTO public.scheduled_game_table (game_date, pools_id, topics_id, challenge_id, starts_at) VALUES (current_date, '00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e1', now() + interval '14 minutes');
INSERT INTO public.scheduled_game_pool_table (game_date, pools_id) VALUES (current_date, '00000000-0000-0000-0000-0000000000b1');
SET session_replication_role = origin;
-- Who is asking: SELECT pg_temp.as_user(1)
CREATE FUNCTION pg_temp.as_user(i int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-0000-0000-00000000000' || i, 'role', 'authenticated')::text, false),
         set_config('request.headers', '{"cf-ipcountry":"NG","cf-connecting-ip":"10.0.0.1"}', false) $$;
CREATE FUNCTION pg_temp.u(i int) RETURNS uuid LANGUAGE sql AS $$ SELECT ('00000000-0000-0000-0000-00000000000' || i)::uuid $$;
-- The one mission and one achievement the live tables hold (28 Dec 2026).
INSERT INTO public.reward_table (reward_id, reward_value, reward_limit, reward_type, reward_expires_hour, reward_instruction) VALUES ('00000000-0000-0000-0000-000000000aa1', 50, 10, 'RewardType.redeem_code', 168, '{"en":"First Quiz"}'), ('00000000-0000-0000-0000-000000000aa2', 100, 10, 'RewardType.redeem_code', 168, '{"en":"First Quiz"}');
INSERT INTO public.mission_table (mission_type, mission_requirement, reward_id, sort_created_id, mission_title, mission_description, country_control, language_control) VALUES ('MissionType.first_quiz', '{"count":1}', '00000000-0000-0000-0000-000000000aa1', 1, '{"en":"First Quiz"}', '{"en":"Play your first quiz."}', '{}', '{}');
INSERT INTO public.achievements_table (achievements_type, achievements_requirement, reward_id, sort_created_id, achievements_title, achievements_description) VALUES ('AchievementType.first_top', '{"count":1,"rank_category":"Position.top"}', '00000000-0000-0000-0000-000000000aa2', 1, '{"en":"Achieve Your First Top Category"}', '{"en":"Play a quiz."}');
