// A whole paid game on the live rules, in memory: money in, join, play, prizes, makers' pay, money out, and the hourly
// money check at every stop. Nothing here connects anywhere. Run it before the first real game and after any change to
// joining, prizes, play credit, the makers' share or payments.
//   node dryrun/rehearse-game.mjs [migration ...]     (with changes not live yet put on first; VERBOSE=1 prints the warnings as they come)
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { mirrorDb, ROOT } from './mirror-db.mjs';

const read = (p) => readFileSync(join(ROOT, p), 'utf8').replace(/\r/g, '');
const extra = process.argv.slice(2);
const { db } = await mirrorDb({ skip: extra });
const said = []; // every WARNING the live functions raise: they swallow errors into these, so an unexpected one is a finding
const onNotice = (n) => { if (n.severity === 'WARNING') { said.push(n.message); if (process.env.VERBOSE === '1') console.log('     warning:', n.message); } };
const run = (sql) => db.exec(sql, { onNotice });
const rows = async (sql, p = []) => (await db.query(sql, p, { onNotice })).rows;
const one = async (sql, p = []) => { const r = (await rows(sql, p))[0]; return r ? Object.values(r)[0] : null; };
let bad = 0;
const say = (ok, what, seen = '') => { if (!ok) bad++; console.log(ok ? 'ok  ' : 'FAIL', what, ok && !process.env.VERBOSE ? '' : seen === '' ? '' : `=> ${typeof seen === 'string' ? seen : JSON.stringify(seen)}`); return ok; };
const near = (a, b, by = 0.02) => Math.abs(Number(a) - Number(b)) <= by;

for (let i = 0; i < 30; i++) { try { await run(`BEGIN;\n${read('dryrun/seed.sql')}\nCOMMIT;`); break; } catch (e) { await db.exec('ROLLBACK'); if (i === 29) throw e; } }

for (const n of extra) { await run(read(`schema/${n}.sql`)); console.log('with', n); }

// ── The people: 1, 2, 3, 5, 6 and 7 play; 4 wrote the questions, 8 checked them. Wallets and rates as they are live.
const u = (i) => `00000000-0000-0000-0000-00000000000${i}`, PLAY = [1, 2, 3, 5, 6, 7];
const STARTER = '00000000-0000-0000-0000-0000000000e9', TOPIC = '00000000-0000-0000-0000-0000000000f1';
const COIN = '00000000-0000-0000-0000-00000000aa01', NGN = '00000000-0000-0000-0000-00000000aa02', bank = (i) => `00000000-0000-0000-0000-0000000b000${i}`;
await run(`
SET session_replication_role = replica;
INSERT INTO users_table (users_id, users_username, users_names, users_email, users_dob, users_sex, roles_id, country_id, language_id, users_phone, users_login_type)
  SELECT ('00000000-0000-0000-0000-00000000000' || i)::uuid, 'player' || i, 'Player' || i || ' Test', 'p' || i || '@test.invalid', '1995-01-01', 'Gender.male', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000c1', gen_random_uuid(), '+23480000000' || i, 'UserLoginType.email' FROM generate_series(5, 8) i;
INSERT INTO auth.users (id) SELECT ('00000000-0000-0000-0000-00000000000' || i)::uuid FROM generate_series(1, 8) i ON CONFLICT DO NOTHING;
INSERT INTO personal.users_balance_table (users_id) SELECT ('00000000-0000-0000-0000-00000000000' || i)::uuid FROM generate_series(1, 8) i ON CONFLICT DO NOTHING; -- both ways of signing up make this row
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a2', 'Roles.creator', '{"en":"Creator"}', 2), ('00000000-0000-0000-0000-0000000000a3', 'Roles.reviewer', '{"en":"Reviewer"}', 3);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a2' WHERE users_id = '${u(4)}'; UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a3' WHERE users_id = '${u(8)}';
DELETE FROM scheduled_game_pool_table; DELETE FROM scheduled_game_table; DELETE FROM pools_table;
INSERT INTO question_time_table (question_time_id, question_time_value) VALUES ('00000000-0000-0000-0000-00000000a701', 15);
INSERT INTO question_type_table (question_type_id, question_type_local_identity, question_type_identity) VALUES ('00000000-0000-0000-0000-00000000a801', 'QuestionType.one_choice', '{"en":"One choice"}');
UPDATE questions_table SET question_time_id = '00000000-0000-0000-0000-00000000a701', question_type_id = '00000000-0000-0000-0000-00000000a801', questions_created_by = '{"en":"${u(4)}"}', questions_reviewed_by = '{"en":"${u(8)}"}';
INSERT INTO questions_table (sort_created_id, sort_updated_id, topics_id, question_time_id, question_type_id, topic_category_id, questions_identity, questions_visible, questions_bank, approval_status, questions_created_by, questions_reviewed_by, country_control, language_control, age_control, gender_control)
  SELECT 'more' || i, 'more' || i, q.topics_id, q.question_time_id, q.question_type_id, q.topic_category_id, jsonb_build_object('en', 'More ' || i), true, 'paid', q.approval_status, q.questions_created_by, q.questions_reviewed_by, q.country_control, q.language_control, q.age_control, q.gender_control FROM (SELECT * FROM questions_table LIMIT 1) q, generate_series(1, 60) i;
INSERT INTO options_table (questions_id, options_is_correct, options_identity) SELECT questions_id, k = 1, jsonb_build_object('en', 'Option ' || k) FROM questions_table, generate_series(1, 4) k;
INSERT INTO challenge_table (challenge_id, challenge_key, challenge_min_participants, challenge_max_participants, challenge_points, challenge_price, challenge_top_share, challenge_mid_share, challenge_bot_share, challenge_question_count, challenge_identity, challenge_rank, game_mode_id, challenge_creator_share, challenge_reviewer_share, challenge_starting_time, challenge_waiting_time, challenge_overhead_time, challenge_ladder, challenge_maker_percent, challenge_prizes_from)
  VALUES ('${STARTER}', 'STARTER', 6, 1000, 2000, 200, 400, 345, 285, 10, '{"en":"STARTER"}', 0, '00000000-0000-0000-0000-0000000000d1', 1, 1, 10, 600, 30, 30, '{"Roles.creator": 12, "Roles.translator": 12, "Roles.administrator": 12, "Roles.reviewer": 13, "Roles.academix_creator": 14, "Roles.academix_reviewer": 15}', now() - interval '1 day');
INSERT INTO payment_wallet_table (payment_wallet_id, payment_wallet_currency, payment_wallet_identity, payment_wallet_buy_rate, payment_wallet_sell_rate, payment_wallet_buy_min, payment_wallet_sell_min, payment_wallet_buy_max, payment_wallet_sell_max, payment_wallet_sell_rate_type, payment_wallet_sell_fee, payment_wallet_buy_rate_type, payment_wallet_buy_fee) VALUES
  ('${COIN}', 'ADC', 'ADC', 1, 1, 0, 0, 1e9, 1e9, 'RateType.FEE', 0, 'RateType.FEE', 0), ('${NGN}', 'NGN', 'Naira', 0.7, 0.7, 100, 100, 1e9, 1e9, 'RateType.PERCENT', 1.4, 'RateType.PERCENT', 1.4);
INSERT INTO wallet_balance_table (payment_wallet_id, currency) VALUES ('${COIN}', 'ADC'), ('${NGN}', 'NGN') ON CONFLICT DO NOTHING;
INSERT INTO payment_method_table (payment_method_id, payment_wallet_id, payment_method_checker, payment_method_identity) VALUES
  ('00000000-0000-0000-0000-00000000ab01', '${COIN}', 'PaymentMethod.academix_coin', '{"en":"Coins"}'), ('00000000-0000-0000-0000-00000000ab02', '${NGN}', 'PaymentMethod.bank_transfer', '{"en":"Bank account"}');
INSERT INTO payment_details_table (payment_details_id, phone, fullname, bank_name, account_number) SELECT ('00000000-0000-0000-0000-0000000c000' || i)::uuid, i::text, 'PLAYER' || i || ' TEST', 'Test Bank', '000000000' || i FROM generate_series(1, 8) i;
INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id, payment_details_id) SELECT ('00000000-0000-0000-0000-0000000b000' || i)::uuid, ('00000000-0000-0000-0000-00000000000' || i)::uuid, '00000000-0000-0000-0000-00000000ab02', ('00000000-0000-0000-0000-0000000c000' || i)::uuid FROM generate_series(1, 8) i;
SET session_replication_role = origin;`);

const server = () => run(`SELECT set_config('request.jwt.claims', '{"role":"service_role"}', false)`);
const as = (i) => run(`SELECT pg_temp.as_user(${i})`);
const bal = async (i) => Number(await one('SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = $1', [u(i)]) ?? 0);
const coins = async (i) => (await one('SELECT create_or_get_academix_profile($1::uuid, $2)', [u(i), 'en'])).payment_profile_id;
const pay = (i, type, from, to, n) => one(`SELECT handle_user_payment($1::uuid, $2::uuid, $3::uuid, $4::numeric, $5, 'en', 'ng', 'm', '31', 'test')`, [u(i), from, to, n, 'TransactionType.' + type]);
const bankSays = (event, ref, n, word) => one(`SELECT update_user_payment($1, $2::numeric, 'NGN', $3, $4, 'ext-1', 'TEST', 5)`, [event, n, word, ref]);
const enter = (i, pool = null, topic = TOPIC) => one(`SELECT create_or_join_public_quiz_pool($1::uuid, $2::uuid, $3::uuid, 'en', 'ng', 'm', '31', $4::uuid, NULL)`, [u(i), topic, STARTER, pool]);
const game = async (id) => (await rows('SELECT * FROM pools_table WHERE pools_id = $1', [id]))[0];
// The clock: what Amazon's scheduler does when the time of a step has come.
const step = async (id) => { await server(); const job = (await game(id)).pools_job; await run(`UPDATE pools_table SET pools_job_end_at = (clock_timestamp() - interval '1 second')::text WHERE pools_id = '${id}'`); await rows('SELECT update_pool_status($1::uuid, $2)', [id, job]); return (await game(id))?.pools_job; };
const found = async (what) => { const r = await rows('SELECT * FROM _money_found()'); say(r.length === 0, `the money check finds nothing wrong ${what}`, r); };
// One player's whole game through the calls the website makes: a question, its options once they may be seen, an answer.
async function play(i, id, right, { fast = false } = {}) {
  await as(i); let n = 0;
  for (; n < 30; n++) {
    const q = await one(`SELECT quiz_next_question('en', $1::uuid)`, [id]);
    if (q.status !== 'Question.served') return { n, end: q.status };
    const pq = q.question.pools_question_id;
    await run(`UPDATE pools_question_serve_table SET served_at = clock_timestamp() - interval '4 seconds' WHERE pools_question_id = '${pq}' AND users_id = '${u(i)}'`);
    const o = await one(`SELECT quiz_reveal_options('en', $1::uuid)`, [pq]);
    if (o.status !== 'Options.ready' || o.options_data.length !== 4) return { n, end: o.status, o };
    if (!fast) await run(`UPDATE pools_question_serve_table SET revealed_at = clock_timestamp() - interval '${3 + (i % 3)} seconds' WHERE pools_question_id = '${pq}' AND users_id = '${u(i)}'`);
    const key = await one('SELECT options_id FROM options_table o JOIN pools_question_table p USING (questions_id) WHERE p.pools_question_id = $1 AND o.options_is_correct', [pq]);
    const pick = o.options_data.find((x) => (x.options_id === key) === n < right);
    const s = await one(`SELECT submit_question_tracker('en', $1::jsonb)`, [JSON.stringify({ pools_question_id: pq, time_taken: 3, option_data: [{ options_id: pick.options_id, options_identity: 'x' }], signals: fast ? { left_app: 1, paste: 1 } : {} })]);
    if (s.status !== 'Submission.success' || (s.question_status === 'Question.completed') !== n < right) return { n, end: s.status, s };
  }
  return { n, end: 'never ended' };
}
const settled = async (id, label, entries) => {
  const g = await game(id), prizes = Number(await one('SELECT sum(pools_members_paid_amount) FROM pools_members_table WHERE pools_id = $1', [id])), makers = Number(await one('SELECT coalesce(sum(amount), 0) FROM contributor_earning_table WHERE pools_id = $1', [id]));
  say(g.pools_status === 'Pools.closed' && g.pools_completed_at && g.pools_paid_at && g.pools_ledger_written_at, `${label}: closed, prizes paid, makers paid, books written`, [g.pools_job, g.pools_ranked_at, g.pools_rewarded_at, g.pools_completed_at, g.pools_paid_at, g.pools_ledger_written_at]);
  say(near(prizes + makers + Number(g.pools_platform_kept), entries), `${label}: ${prizes} in prizes + ${makers} to the makers + ${Number(g.pools_platform_kept)} kept = the ${entries} that came in`, [prizes, makers, g.pools_platform_kept]);
  return { prizes, makers, kept: Number(g.pools_platform_kept) };
};

// ── 1. Money in: N1,000 each, which is 700 coins. The bank says yes once; a second yes and a wrong amount do nothing.
for (const i of PLAY) {
  await server(); const r = await pay(i, 'top_up', bank(i), await coins(i), 1000), t = r.transaction_details ?? {}, due = Number(r.transfer_amount);
  if (i === 1) {
    say(r.status === 'Payment.success' && await bal(1) === 0, 'adding money: nothing is credited before the bank says yes', r);
    say(await bankSays('charge', t.transaction_sender_reference, due - 500, 'SUCCESSFUL') === null && await bal(1) === 0, 'a payment of the wrong amount is not credited');
  }
  await bankSays('charge', t.transaction_sender_reference, due, 'SUCCESSFUL');
  await bankSays('charge', t.transaction_sender_reference, due, 'SUCCESSFUL');
  if (await bal(i) !== 700) say(false, `player ${i} added N1,000`, await bal(i));
  await rows('SELECT write_wallet_ledger_entry($1::uuid)', [t.transaction_id]);
}
say((await Promise.all(PLAY.map(bal))).every((b) => b === 700), 'six people added N1,000 and each has 700 coins, once', await Promise.all(PLAY.map(bal)));
await found('after money in');

// ── 2. Too few players: four join, the time runs out, every coin comes back.
await server(); let r = await enter(1); const few = r.quiz_pool?.pools_id ?? await one(`SELECT pools_id FROM pools_members_table WHERE users_id = '${u(1)}'`);
say(r.status === 'PoolStatus.engaged' && await bal(1) === 500, 'joining holds 200 coins', r);
for (const i of [2, 3, 5]) await enter(i);
say((await enter(1)).status === 'PoolStatus.this_active' && await bal(1) === 500, 'joining twice does not pay twice');
say(await one('SELECT count(DISTINCT pools_id)::int FROM pools_members_table') === 1 && (await game(few)).pools_members_count === 4, 'all four are in the same game', (await game(few)).pools_members_count);
say(await step(few) === 'PoolJob.cancelled' && (await Promise.all(PLAY.map(bal))).every((b) => b === 700), 'too few players: cancelled, and all four have their 200 back', await Promise.all(PLAY.map(bal)));
await found('after a cancelled game');

// ── 3. The game: six join, answer 10 questions, and are paid by place.
await server(); r = await enter(1); const id = await one(`SELECT m.pools_id FROM pools_members_table m JOIN pools_table p USING (pools_id) WHERE m.users_id = '${u(1)}' AND p.pools_status = 'Pools.open'`);
for (const i of PLAY.slice(1)) await enter(i, id);
say((await game(id))?.pools_members_count === 6, 'six join by the game\'s id', [r.status, (await game(id))?.pools_members_count]);
const wrote = await enter(4, id); say(wrote.status !== 'PoolStatus.engaged' && await bal(4) === 0, 'the person who wrote the questions cannot join', wrote.status);
say(await step(id) === 'PoolJob.start_pool' && (await game(id)).pools_status === 'Pools.active', 'it starts and the entries are taken', [(await game(id)).pools_job, (await game(id)).pools_status]);
await as(1); say((await one(`SELECT quiz_next_question('en', $1::uuid)`, [id])).status === 'Pool.not_allowed', 'nobody sees a question before the start');
say(await step(id) === 'PoolJob.pool_period', 'the questions open');
const RIGHT = { 1: 9, 2: 8, 3: 7, 5: 5, 6: 3, 7: 0 };
for (const i of PLAY) { const p = await play(i, id, RIGHT[i]); if (p.n !== 10 || p.end !== 'Quiz.done') say(false, `player ${i} plays all ten`, p); }
await as(4); say((await one(`SELECT quiz_next_question('en', $1::uuid)`, [id])).status === 'Pool.not_allowed', 'someone who did not join sees nothing');
await step(id);
const place = await rows('SELECT right(users_id::text, 1)::int AS who, pools_members_rank::int AS place, pools_members_paid_amount::numeric AS won FROM pools_members_table WHERE pools_id = $1 ORDER BY pools_members_rank', [id]);
say(place.map((p) => p.who).join() === PLAY.join(), 'places follow right answers', place);
const s1 = await settled(id, 'the game', 1200);
say(place.every((p, k) => Number(p.won) >= 20 && (!k || Number(p.won) < Number(place[k - 1].won))), `each place wins less than the one above and the last gets a tenth back: ${place.map((p) => Number(p.won)).join(', ')}`);
say((await Promise.all(place.map(async (p) => near(await bal(p.who), 500 + Number(p.won))))).every(Boolean), 'every prize is in its winner\'s balance', await Promise.all(PLAY.map(bal)));
say(near(await bal(4) + await bal(8), s1.makers), `the writer has ${await bal(4)} and the checker ${await bal(8)}`);
await server(); for (const job of ['PoolJob.pool_period', 'PoolJob.start_pool']) await rows('SELECT update_pool_status($1::uuid, $2)', [id, job]); await rows('SELECT record_pool($1::uuid)', [id]);
say((await Promise.all(place.map(async (p) => near(await bal(p.who), 500 + Number(p.won))))).every(Boolean), 'the clock ringing again pays nobody twice', await Promise.all(PLAY.map(bal)));
say(near(await one(`SELECT coalesce(sum(amount), 0) FROM income_ledger_table WHERE kind = 'income' AND pools_id = '${id}'`), s1.kept, 0.1), 'what was kept is split into the envelopes', await rows('SELECT * FROM income_ledger_table LIMIT 3'));
await found('after the game');

// ── 4. Money out: the winner withdraws; the bank refuses the first, pays the second.
const had = await bal(1), sum = 500, cost = +(sum * 0.7 * 1.014).toFixed(4);
await server(); r = await pay(1, 'withdraw', await coins(1), bank(1), sum);
say(r.status === 'Payment.success' && near(await bal(1), had - cost), `the winner withdraws N${sum}: ${cost} coins leave with the fee`, [r.status, r.error, had, await bal(1)]);
const w1 = r.transaction_details?.transaction_id, w1ref = await one('SELECT transaction_receiver_reference FROM transaction_table WHERE transaction_id = $1', [w1]);
const float = (fw, t) => one('SELECT check_wallet_balance_for_withdrawal($1::uuid, $2::numeric, $3::numeric, $4::uuid)', [NGN, sum, fw, t]);
say((await float(100, w1)).can_proceed === false && (await float(null, w1)).can_proceed === false && (await float(5000, w1)).can_proceed === true, 'it is sent only when Flutterwave holds enough');
await bankSays('transfer', w1ref, sum, 'FAILED'); await bankSays('transfer', w1ref, sum, 'FAILED');
say(near(await bal(1), had), 'the bank refuses: coins and fee come back, once', await bal(1));
await server(); r = await pay(1, 'withdraw', await coins(1), bank(1), sum); const w2 = r.transaction_details?.transaction_id;
await bankSays('transfer', await one('SELECT transaction_receiver_reference FROM transaction_table WHERE transaction_id = $1', [w2]), sum, 'SUCCESSFUL');
await rows('SELECT write_wallet_ledger_entry($1::uuid)', [w2]); await rows('SELECT write_wallet_ledger_entry($1::uuid)', [w2]);
say(near(await bal(1), had - cost) && await one('SELECT transaction_ledger_status FROM transaction_table WHERE transaction_id = $1', [w2]) === 'written', 'the bank pays: the balance stays down and the books say so, once', await bal(1));
await server(); r = await pay(1, 'withdraw', await coins(1), bank(1), 5000); say(r.status === 'Payment.insufficient_balance', 'nobody withdraws more than they have', r.status);
await server(); const house = (await one("SELECT create_or_get_wallet_profile($1::uuid, '', '', '', '')", [u(2)])).payment_profile_id, was = await Promise.all([bal(1), bal(2)]);
await run(`SELECT set_config('request.path', '/rpc/handle_user_payment', false)`); // as the payment service asks
const theft = {};
for (const [what, type, from, to, n] of [['a prize from nowhere', 'participation', house, await coins(2), 1000], ['somebody else\'s coins', 'withdraw', await coins(1), bank(2), 100], ['the house\'s coins', 'withdraw', house, bank(2), 100], ['not a number', 'withdraw', await coins(2), bank(2), 'NaN']]) {
  await run('BEGIN'); const t = await pay(2, type, from, to, n); if (t.status === 'Payment.success') theft[what] = [await bal(1), await bal(2)]; await run('ROLLBACK');
}
await run(`SELECT set_config('request.path', '', false)`);
say(!Object.keys(theft).length, 'nobody takes money that is not theirs by asking the payment service for it', { balances_before: was, went_through: theft });
await found('after money out');

// ── 5. A second game: one enters on play credit, one plays like a cheat and wins.
const before = await Promise.all(PLAY.map(bal)); await server();
await rows(`SELECT treasury_fund(1000, 'owner', 'rehearsal', NULL)`); await rows(`SELECT treasury_fund(1000, 'owner', 'rehearsal', $1)`, ['promo']);
const code = await one(`INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id, redeem_code_visible, redeem_code_source) VALUES ('TESTCREDIT', 200, 'PLAY CREDIT', '${u(2)}', false, 'INVITE') RETURNING redeem_code_id`);
r = await enter(1); const id2 = await one(`SELECT m.pools_id FROM pools_members_table m JOIN pools_table p USING (pools_id) WHERE m.users_id = '${u(1)}' AND p.pools_status = 'Pools.open'`);
for (const i of PLAY.slice(1)) { const e = await enter(i, id2); if (e.status !== 'PoolStatus.engaged') say(false, `player ${i} joins the second game`, e); }
say(code && await bal(2) === before[1], 'a person with play credit pays with it, not with coins', [await bal(2), before[1]]);
await step(id2); await step(id2);
for (const i of PLAY) { const p = await play(i, id2, i === 7 ? 10 : RIGHT[i], { fast: i === 7 }); if (p.n !== 10) say(false, `player ${i} plays the second game`, p); }
await step(id2);
const hold = (await rows('SELECT right(users_id::text, 1)::int AS who, amount::numeric, hold_status, score FROM prize_hold_table WHERE pools_id = $1', [id2]));
say(hold.length === 1 && hold[0].who === 7 && near(await bal(7), before[5] - 200), 'the one who left the app and pasted wins, and the prize is held for people to look at', [hold, await bal(7), before[5]]);
const won2 = Object.fromEntries((await rows('SELECT right(users_id::text, 1)::int AS who, pools_members_paid_amount::numeric AS won FROM pools_members_table WHERE pools_id = $1', [id2])).map((x) => [x.who, Number(x.won)]));
say(won2[2] > 0 && near(await bal(2), before[1] + won2[2]), `a win on play credit is paid in coins: ${won2[2]}`, [await bal(2), before[1], won2]);
await found('while a prize is held');
await run(`UPDATE prize_hold_table SET created_at = now() - interval '73 hours'`); await server(); await rows('SELECT integrity_release_overdue()');
say(near(await bal(7), before[5] - 200 + Number(hold[0]?.amount)), 'nobody decides for three days: it is paid', [await bal(7), hold]);
await settled(id2, 'the second game', 1200);
await found('at the end');

// ── 6. A duel: two people, 300 each, starts by itself when the second joins; the winner gets 450. Then one where nobody answers (_quiz_09).
await run(`SET session_replication_role = replica;
  INSERT INTO game_mode_table (game_mode_id, game_mode_identity, game_mode_checker) VALUES ('00000000-0000-0000-0000-0000000000d2', '{"en":"Duel"}', 'GameMode.1v1');
  INSERT INTO challenge_table SELECT (jsonb_populate_record(c, '{"challenge_id":"00000000-0000-0000-0000-0000000000e8","challenge_key":"A-3","challenge_rank":9,"challenge_identity":{"en":"DUEL"},"game_mode_id":"00000000-0000-0000-0000-0000000000d2","challenge_min_participants":2,"challenge_max_participants":2,"challenge_price":300,"challenge_top_share":450,"challenge_mid_share":0,"challenge_bot_share":0,"challenge_ladder":null}')).* FROM challenge_table c WHERE challenge_id = '${STARTER}';
  SET session_replication_role = origin;`);
const duel = (i) => one(`SELECT create_or_join_public_quiz_pool($1::uuid, $2::uuid, '00000000-0000-0000-0000-0000000000e8', 'en', 'ng', 'm', '31', NULL, NULL)`, [u(i), TOPIC]);
const inDuel = (i) => one(`SELECT m.pools_id FROM pools_members_table m JOIN pools_table p USING (pools_id) WHERE m.users_id = '${u(i)}' AND p.pools_status IN ('Pools.open', 'Pools.sealed')`);
let extraKept = 0;
{
  const label = 'a duel', bx = await bal(3), by = await bal(5); await server(); await duel(3); const second = await duel(5), d = await inDuel(3), g = await game(d);
  say(g?.pools_status === 'Pools.sealed' && new Date(g.pools_job_end_at) - Date.now() < 6000, `${label}: full with two, and it starts in 5 seconds`, [g?.pools_status, g?.pools_job_end_at, second.status]);
  await step(d); await step(d); await play(3, d, 6); await play(5, d, 4); await step(d);
  extraKept += (await settled(d, label, 600)).kept;
  const now = [await bal(3) - bx, await bal(5) - by]; say(near(now[0], 150) && near(now[1], -300), `${label}: the winner is 150 up, the other 300 down`, now);
  await found(`after ${label}`);
}
// Nobody picks an answer: every entry comes back, coins to the one and play credit to the other, though one of them watched the questions go by.
{
  await server(); await run(`INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id, redeem_code_visible, redeem_code_source) VALUES ('TESTCREDIT2', 300, 'PLAY CREDIT', '${u(2)}', false, 'INVITE')`);
  const credit = async () => Number(await one('SELECT coalesce(sum(remaining), 0) FROM _play_credit_lots($1::uuid) WHERE live', [u(2)])), books = async () => Number(await one("SELECT outstanding FROM credit_treasury_table WHERE currency = 'ADC'"));
  const bx = await bal(1), by = await bal(2), c0 = await credit(), k0 = await books(); await duel(1); await duel(2); const d = await inDuel(1);
  await step(d); await step(d); say(near(await bal(1), bx - 300) && near(await bal(2), by) && await credit() === c0 - 300 && await books() === k0 - 300, 'the duel nobody answers: 300 coins and 300 play credit are taken at the start', [await bal(1) - bx, await credit(), c0, await books(), k0]);
  await as(1); for (let n = 0; n < 3; n++) { const q = await one(`SELECT quiz_next_question('en', $1::uuid)`, [d]); await run(`UPDATE pools_question_serve_table SET served_at = clock_timestamp() - interval '9 minutes', revealed_at = clock_timestamp() - interval '8 minutes' WHERE pools_question_id = '${q.question.pools_question_id}'`); }
  await one(`SELECT quiz_next_question('en', $1::uuid)`, [d]); say(await one('SELECT count(*)::int FROM question_tracker_table t JOIN pools_question_table q USING (pools_question_id) WHERE q.pools_id = $1', [d]) >= 3, 'one of them opens the questions and lets three run out');
  await step(d); await server(); await rows('SELECT record_pool($1::uuid)', [d]); const g = await game(d);
  say(g.pools_job === 'PoolJob.cancelled' && !g.pools_paid_at && !g.pools_platform_kept && near(await bal(1), bx) && near(await bal(2), by), 'nobody won: the coins are back, once, and nobody was paid', [g.pools_job, await bal(1) - bx, await bal(2) - by]);
  say(await credit() === c0 && await books() === k0, 'the play credit is back and the credit books owe it again', [await credit(), c0, await books(), k0]);
  say(await one(`SELECT count(*)::int FROM notification_table WHERE once_key = 'game:${d}' AND kind = 'game_cancelled' AND facts ->> 'why' = 'nobody'`) === 2, 'both are told why');
  say((await duel(1)).status === 'PoolStatus.engaged', 'and they can play again at once'); await server(); await step(await inDuel(1)); say(near(await bal(1), bx), 'left alone, that one comes back too', await bal(1) - bx);
  await run("UPDATE redeem_code_table SET redeem_code_active = false WHERE redeem_code_value = 'TESTCREDIT2'"); await found('after the duel nobody answered');
}

// ── 7. The first real paid game, exactly as it will be put on (schema/_paid_01_first_game), here for tomorrow.
const lagos = (n) => new Date(Date.now() + 3600e3 + n * 864e5).toISOString().slice(0, 10), dated = (f) => read(`schema/_paid_01_first_game${f}.sql`).replaceAll('2027-01-02', lagos(1)).replaceAll('2027-01-03', lagos(2));
await run(`DELETE FROM scheduled_game_table; UPDATE challenge_table SET challenge_visible = false WHERE challenge_id = '${STARTER}'`);
await run(dated('')); await run(`BEGIN;\n${dated('.test')}\nROLLBACK;`); say(true, 'tomorrow at 8pm there is one game, found by everybody, and none the day after');
const day = async () => one("SELECT get_scheduled_game('en')");
let t = await day(); const b7 = await Promise.all(PLAY.map(bal)); await server(); await enter(1, t.pools_id, t.topics_id); await enter(2, t.pools_id, t.topics_id);
await server(); await run(dated('.rollback'));
say((await Promise.all(PLAY.map(bal))).every((b, k) => near(b, b7[k])) && (await day()).status === 'Games.none', 'called off before the start: both entries come back and the game is gone', [b7, await Promise.all(PLAY.map(bal)), (await day()).status]);
await run(dated('')); t = await day(); await server(); for (const i of PLAY) { const e = await enter(i, t.pools_id, t.topics_id); if (e.status !== 'PoolStatus.engaged') say(false, `player ${i} joins the 8pm game`, e); }
say((await day()).players === 6 && (await game(t.pools_id)).pools_job === 'PoolJob.waiting', 'six join from Home and it waits for 8pm', (await day()).players);
await step(t.pools_id); await step(t.pools_id); for (const i of PLAY) { const p = await play(i, t.pools_id, RIGHT[i]); if (p.n !== 10) say(false, `player ${i} plays the 8pm game`, p); } await step(t.pools_id);
extraKept += (await settled(t.pools_id, 'the 8pm game', 1200)).kept;
await found('after the 8pm game'); await run(dated('.rollback'));
say(!(await one(`SELECT challenge_visible FROM challenge_table WHERE challenge_id = '${STARTER}'`)) && await one('SELECT count(*)::int FROM pools_members_table WHERE pools_id = $1', [t.pools_id]) === 6, 'afterwards it is hidden again and the results stay');

// Every coin people hold, plus what was kept and withdrawn, is a coin somebody added or a credit the pots paid for.
const all = Number(await one('SELECT sum(users_balance_amount) FROM personal.users_balance_table')), kept = Number(await one('SELECT sum(pools_platform_kept) FROM pools_table'));
say(near(all + kept + cost, 6 * 700 + 200, 0.1), `in: 4,200 coins and 200 credit. Out: ${all.toFixed(2)} held by people + ${kept.toFixed(2)} kept + ${cost} withdrawn`, all + kept + cost);
const odd = [...new Set(said)].filter((w) => !/end_pool_quiz: Pool .* is already closed|^# \d+: aborting transaction/.test(w));
say(odd.length === 0, 'the live functions raised no warning', odd); // "aborting transaction" is this copy saying we undid a theft above
console.log(bad ? `${bad} failed` : 'ALL OK');
process.exit(bad ? 1 : 0);
