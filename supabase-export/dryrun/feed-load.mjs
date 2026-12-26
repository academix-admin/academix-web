// How the feed holds up with 20,000 quizzes and 200,000 marks, on the local copy: node dryrun/feed-load.mjs
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { mirrorDb, ROOT } from './mirror-db.mjs';
const read = (f) => readFileSync(join(ROOT, f), 'utf8').replace(/\r/g, '');
const { db } = await mirrorDb();
for (let i = 0; i < 6; i++) try { await db.exec(`BEGIN;${read('dryrun/seed.sql')}COMMIT;`); break; } catch { await db.exec('ROLLBACK'); }
const has = async (name) => (await db.query(`SELECT to_regclass('public.${name}') IS NOT NULL AS y`)).rows[0].y;
if (!(await has('feed_quiz_table'))) await db.exec(read('schema/_feed_01_quiz_feed.sql'));
if (!(await has('topic_count_table'))) await db.exec(read('schema/_public_01_feed_and_counts.sql'));
// The mirror has the tables and not their rows.
await db.exec(`INSERT INTO feed_topic_table (feed_topic, names, position) SELECT x, jsonb_build_object('en', x), n FROM unnest(ARRAY['food','football','money','music','science','words','maths','tech','nature','skills','nigeria','world']) WITH ORDINALITY u(x, n) ON CONFLICT DO NOTHING;
  INSERT INTO feed_setting_table (official) VALUES ('00000000-0000-0000-0000-000000000004') ON CONFLICT DO NOTHING;`);
await db.exec(`SET session_replication_role = replica;
INSERT INTO users_table (users_id, users_username, users_names, users_email, users_dob, users_sex, roles_id, country_id, language_id, users_phone, users_login_type, sort_created_id)
  SELECT md5('u' || i)::uuid, 'maker' || i, 'Maker ' || i, 'm' || i, '1995-01-01', 'Gender.male', gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), '1' || i, 'x', 'load' || i FROM generate_series(1, 1000) i;
INSERT INTO share_quiz_table (share_quiz_id, share_quiz_code, share_quiz_owner, share_quiz_title) SELECT md5('z' || i)::uuid, 'c' || i, md5('u' || (i % 1000 + 1))::uuid, 'Quiz ' || i || ' ' || (ARRAY['jollof','eagles','lagos','planet','profit','river'])[i % 6 + 1] FROM generate_series(1, 20000) i;
INSERT INTO share_question_table (share_question_id, share_quiz_id, share_question_position, share_question_body) SELECT md5('q' || i || '-' || n)::uuid, md5('z' || i)::uuid, n, 'Question ' || n || ' of ' || i FROM generate_series(1, 20000) i, generate_series(1, 3) n;
INSERT INTO share_option_table (share_question_id, share_option_position, share_option_body, share_option_is_correct) SELECT share_question_id, o, 'Option ' || o, o = 1 FROM share_question_table, generate_series(1, 4) o;
INSERT INTO feed_quiz_table (share_quiz_id, feed_topic, locale, scene, beat, maker, state_code, quality, published_at, shows, plays, finishes)
  SELECT s.share_quiz_id, t.feed_topic, 'en', 'food', 'food', s.share_quiz_owner, 'LA', random() * 5, now() - random() * interval '60 days', 100, 20, 15
    FROM (SELECT *, row_number() OVER () AS n FROM share_quiz_table WHERE share_quiz_code LIKE 'c%' AND share_quiz_title LIKE 'Quiz %') s JOIN feed_topic_table t ON t.position = s.n % 12 + 1;
INSERT INTO feed_search_table SELECT f.share_quiz_id, _feed_plain(s.share_quiz_title || ' ' || t.words) FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) JOIN feed_topic_table t ON t.feed_topic = f.feed_topic;
INSERT INTO feed_seen_table (users_id, share_question_id, share_quiz_id, seen_at, was_right, answered_at) SELECT '00000000-0000-0000-0000-000000000002', share_question_id, share_quiz_id, now() - random() * interval '20 days', random() > 0.4, now() FROM share_question_table ORDER BY random() LIMIT 5000;
INSERT INTO feed_mark_table (users_id, share_quiz_id, kind, state_code, created_at) SELECT md5('u' || (random() * 999 + 1)::int)::uuid, md5('z' || (random() * 19999 + 1)::int)::uuid, 'like', 'LA', now() - random() * interval '10 days' FROM generate_series(1, 200000) ON CONFLICT DO NOTHING;
INSERT INTO users_followers_table (users_id, users_creator_id) SELECT '00000000-0000-0000-0000-000000000002', md5('u' || i)::uuid FROM generate_series(1, 100) i;
CREATE SEQUENCE IF NOT EXISTS load_event; ALTER TABLE feed_event_table ALTER event_id DROP IDENTITY IF EXISTS; ALTER TABLE feed_event_table ALTER event_id SET DEFAULT nextval('load_event');   -- the mirror has no identity columns
INSERT INTO feed_event_table (share_quiz_id, kind) SELECT md5('z' || (random() * 19999 + 1)::int)::uuid, 'show' FROM generate_series(1, 20000);
UPDATE feed_quiz_table SET checked_at = now() WHERE random() < 0.5;
INSERT INTO topics_table (sort_created_id, sort_updated_id, topics_id, topic_category_id, topics_identity, topics_visible, visibility, approval_status, topics_created_by, country_control, language_control, age_control, gender_control)
  SELECT 'load' || i, 'load' || i, md5('t' || i)::uuid, topic_category_id, '{"en":"Topic"}', true, 'public', approval_status, topics_created_by, country_control, language_control, age_control, gender_control FROM topics_table, generate_series(1, 200) i WHERE topics_id = '00000000-0000-0000-0000-0000000000f1';
INSERT INTO questions_table (sort_created_id, sort_updated_id, topics_id, question_time_id, question_type_id, topic_category_id, questions_identity, questions_visible, questions_bank, approval_status, questions_created_by, questions_reviewed_by, country_control, language_control, age_control, gender_control)
  SELECT 'load' || i, 'load' || i, md5('t' || (i % 200 + 1))::uuid, question_time_id, question_type_id, topic_category_id, jsonb_build_object('en', 'Bank ' || i), true, 'paid', approval_status, CASE WHEN i % 2 = 0 THEN questions_created_by ELSE jsonb_build_object('en', md5('u' || (i % 1000 + 1))) END, questions_reviewed_by, country_control, language_control, age_control, gender_control
    FROM (SELECT * FROM questions_table LIMIT 1) q, generate_series(1, 100000) i;
SET session_replication_role = origin; ANALYZE;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000002","role":"authenticated"}', false);
SELECT set_config('request.headers', '{"cf-region-code":"LA"}', false); SELECT feed_pick('{food,football,money}');`);
const time = async (name, sql, n = 6) => { const t = []; let size = 0; for (let i = 0; i < n; i++) { const a = performance.now(); const r = await db.query(sql); t.push(performance.now() - a); size = JSON.stringify(r.rows[0]).length; } t.sort((a, b) => a - b); console.log(name.padEnd(28), `middle ${t[n >> 1].toFixed(0)} ms, worst ${t[n - 1].toFixed(0)} ms, ${(size / 1024).toFixed(1)} KB`); };
await time('next 6 cards', `SELECT feed_next('en')`); await time('following', `SELECT feed_next('en', 'following')`);
await time('answer', `SELECT _feed_answer('00000000-0000-0000-0000-000000000002', q, (SELECT share_option_id FROM share_option_table WHERE share_question_id = q LIMIT 1)) FROM (SELECT share_question_id q FROM share_question_table ORDER BY random() LIMIT 1) x`);
await time('search "jolof"', `SELECT feed_search('en', 'jolof')`); await time('search "naija river"', `SELECT feed_search('en', 'naija river')`); await time('rising', `SELECT feed_search('en', '')`);
await time('a roll of 20,000 events', `SELECT _feed_roll()`, 1);
await time('count the bank (100,000)', `SELECT _count_roll(true)`, 2); await time('a big maker\'s page', `SELECT host_page('en', '00000000-0000-0000-0000-000000000004')`);
await db.exec(`SELECT set_config('request.jwt.claims', '', false)`);
await time('no account: page 1', `SELECT feed_public('en', 0)`); await time('no account: page 40', `SELECT feed_public('en', 39)`); await time('no account: one quiz', `SELECT feed_public_quiz('c5')`);
process.exit(0);
