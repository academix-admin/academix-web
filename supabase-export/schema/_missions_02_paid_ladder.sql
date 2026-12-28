-- _missions_02_paid_ladder: more missions and achievements that pay play credit, for games with an entry (owner, 28 Dec 2026). There was one
-- of each. Amounts: a finished game of 700 leaves about 7 coins in the missions pot and 7 in the achievements pot. All missions together pay
-- 500 over 100 games (5 a game); all achievements 800 over 50 top finishes (about 300 games, under 3 a game). An empty pot pauses the
-- claim, so Academix never pays more than the pots hold. Progress counts from today: the old counters are per goal.
-- Rollback: _missions_02_paid_ladder.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
UPDATE mission_table SET sort_created_id = 9, mission_title = mission_title || '{"en":"First game","fr":"Première partie"}', mission_description = mission_description || '{"en":"Finish a game with an entry.","fr":"Finissez une partie avec mise."}'
 WHERE mission_type = 'MissionType.first_quiz' AND mission_requirement->>'count' = '1';
UPDATE achievements_table SET sort_created_id = 9, achievements_title = achievements_title || '{"en":"Top finish","fr":"Dans le haut du tableau"}', achievements_description = achievements_description || '{"en":"Finish a game in the top group.","fr":"Finissez une partie dans le meilleur groupe."}'
 WHERE achievements_type = 'AchievementType.first_top' AND achievements_requirement->>'count' = '1';

WITH n(id, ord, need, pays, en, fr) AS (VALUES ('5a1d0001-0000-4000-8000-000000000001'::uuid, 8, 10, 50, 'Regular', 'Habitué'), ('5a1d0001-0000-4000-8000-000000000002', 7, 30, 100, 'Seasoned', 'Aguerri'), ('5a1d0001-0000-4000-8000-000000000003', 6, 100, 300, 'Hundred games', 'Cent parties')),
 old AS (SELECT m.*, r.reward_limit, r.reward_type, r.reward_expires_hour, r.reward_instruction FROM mission_table m JOIN reward_table r USING (reward_id) WHERE mission_type = 'MissionType.first_quiz' AND mission_requirement->>'count' = '1'),
 pay AS (INSERT INTO reward_table (reward_id, reward_value, reward_limit, reward_type, reward_expires_hour, reward_instruction) SELECT n.id, n.pays, o.reward_limit, o.reward_type, o.reward_expires_hour, o.reward_instruction FROM n, old o ON CONFLICT (reward_id) DO NOTHING RETURNING reward_id)
INSERT INTO mission_table (mission_id, mission_type, mission_requirement, reward_id, sort_created_id, mission_title, mission_description, country_control, language_control)
SELECT n.id, o.mission_type, jsonb_build_object('count', n.need), n.id, n.ord, jsonb_build_object('en', n.en, 'fr', n.fr), jsonb_build_object('en', format('Finish %s games with an entry.', n.need), 'fr', format('Finissez %s parties avec mise.', n.need)), o.country_control, o.language_control
  FROM n, old o WHERE n.id IN (SELECT reward_id FROM pay) ON CONFLICT (mission_id) DO NOTHING;

WITH n(id, ord, need, pays, en, fr) AS (VALUES ('5a1d0002-0000-4000-8000-000000000001'::uuid, 8, 5, 100, 'Five at the top', 'Cinq fois en haut'), ('5a1d0002-0000-4000-8000-000000000002', 7, 20, 200, 'Hard to beat', 'Dur à battre'), ('5a1d0002-0000-4000-8000-000000000003', 6, 50, 400, 'Untouchable', 'Intouchable')),
 old AS (SELECT a.*, r.reward_limit, r.reward_type, r.reward_expires_hour, r.reward_instruction FROM achievements_table a JOIN reward_table r USING (reward_id) WHERE achievements_type = 'AchievementType.first_top' AND achievements_requirement->>'count' = '1'),
 pay AS (INSERT INTO reward_table (reward_id, reward_value, reward_limit, reward_type, reward_expires_hour, reward_instruction) SELECT n.id, n.pays, o.reward_limit, o.reward_type, o.reward_expires_hour, o.reward_instruction FROM n, old o ON CONFLICT (reward_id) DO NOTHING RETURNING reward_id)
INSERT INTO achievements_table (achievements_id, achievements_type, achievements_requirement, reward_id, sort_created_id, achievements_title, achievements_description, country_control, language_control)
SELECT n.id, o.achievements_type, o.achievements_requirement || jsonb_build_object('count', n.need), n.id, n.ord, jsonb_build_object('en', n.en, 'fr', n.fr), jsonb_build_object('en', format('Finish in the top group %s times.', n.need), 'fr', format('Finissez %s fois dans le meilleur groupe.', n.need)), o.country_control, o.language_control
  FROM n, old o WHERE n.id IN (SELECT reward_id FROM pay) ON CONFLICT (achievements_id) DO NOTHING;
-- after a rollback they are there but hidden
UPDATE mission_table SET mission_is_active = true WHERE mission_id::text LIKE '5a1d0001-%';
UPDATE achievements_table SET achievements_is_active = true WHERE achievements_id::text LIKE '5a1d0002-%';
COMMIT;
