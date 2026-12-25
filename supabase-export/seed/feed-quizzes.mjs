// Turns feed-quizzes.txt into SQL that posts each quiz as Academix (feed_post_official, _feed_02). Changes nothing itself.
//   node seed/feed-quizzes.mjs            checks the file and counts
//   node seed/feed-quizzes.mjs out.sql    also writes the SQL to run with the service role
import { readFileSync, writeFileSync } from 'node:fs';
const TOPICS = ['football', 'music', 'food', 'nigeria', 'science', 'skills', 'nature', 'money', 'maths', 'words', 'tech', 'world'];
const lines = readFileSync(new URL('./feed-quizzes.txt', import.meta.url), 'utf8').split(/\r?\n/).filter((l) => l.trim() && !/^# /.test(l));
const quizzes = [], wrong = [];
// The right answer must not always sit first: its place comes from the question, so a second run gives the same quiz.
const place = (s) => [...s].reduce((h, c) => (h * 31 + c.codePointAt(0)) >>> 0, 7);
for (const l of lines) {
  if (l.startsWith('## ')) { const [topic, title, pattern] = l.slice(3).split(' | '); quizzes.push({ topic, title, pattern, questions: [] }); if (!TOPICS.includes(topic) || !title || title.length > 80) wrong.push(l); continue; }
  const [, said, rest, note] = /^(.*?) = (.*?) \/\/ (.*)$/.exec(l) ?? [], pattern = quizzes.at(-1).pattern;
  const body = pattern && !said?.endsWith('?') ? pattern.replace('{}', said) : said;   // every question makes sense on its own
  const o = rest?.split(' | ').map((x) => x.trim());
  if (!body || o?.length !== 4 || new Set(o.map((x) => x.toLowerCase())).size !== 4 || body.length > 110 || o.some((x) => x.length > 40) || note.length > 240) { wrong.push(l); continue; }
  const options = o.slice(1).map((x) => ({ body: x, correct: false })); options.splice(place(body) % 4, 0, { body: o[0], correct: true });
  quizzes.at(-1).questions.push({ body, note, options });
}
for (const q of quizzes) if (q.questions.length !== 5) wrong.push(`${q.title}: ${q.questions.length} questions`);
const all = quizzes.flatMap((q) => q.questions.map((x) => x.body + q.title));
if (new Set(all).size !== all.length || new Set(quizzes.map((q) => q.title)).size !== quizzes.length) wrong.push('something is in twice');
if (wrong.length) { console.log('WRONG\n' + wrong.join('\n')); process.exit(1); }
const at = [0, 0, 0, 0]; quizzes.forEach((q) => q.questions.forEach((x) => at[x.options.findIndex((o) => o.correct)]++));
console.log(quizzes.length, 'quizzes,', all.length, 'questions; right answer at place', at.join('/'), TOPICS.map((t) => `${t} ${quizzes.filter((q) => q.topic === t).length}`).join(', '));
for (const q of quizzes) delete q.pattern;
if (process.argv[2]) {
  const list = JSON.stringify(quizzes); if (list.includes('$quiz$')) throw new Error('quote');
  writeFileSync(process.argv[2], `SELECT r ->> 'status' AS status, count(*) FROM (SELECT public.feed_post_official(q ->> 'title', q ->> 'topic', q -> 'questions') AS r FROM jsonb_array_elements($quiz$${list}$quiz$::jsonb) q) x GROUP BY 1;\n`);
}
