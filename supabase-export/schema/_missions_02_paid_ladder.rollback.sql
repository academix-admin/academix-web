-- Hides the added ones (what people reached or were paid stays on record) and puts the first ones' words back.
BEGIN;
UPDATE mission_table SET mission_is_active = false WHERE mission_id::text LIKE '5a1d0001-%';
UPDATE achievements_table SET achievements_is_active = false WHERE achievements_id::text LIKE '5a1d0002-%';
UPDATE mission_table SET sort_created_id = 1, mission_title = mission_title || '{"en":"First Quiz","fr":"Premier quiz"}', mission_description = mission_description || '{"en":"Play your first quiz.","fr":"Jouez à votre premier quiz."}'
 WHERE mission_type = 'MissionType.first_quiz' AND mission_requirement->>'count' = '1';
UPDATE achievements_table SET sort_created_id = 1, achievements_title = achievements_title || '{"en":"Achieve Your First Top Category"}', achievements_description = achievements_description || '{"en":"Play a quiz and get a result for the top category of winners."}'
 WHERE achievements_type = 'AchievementType.first_top' AND achievements_requirement->>'count' = '1';
COMMIT;
