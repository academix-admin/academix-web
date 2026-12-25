# _feed: the quiz feed (ACADEMIX_PLAN Part XI)

**Not applied yet: it waits for the owner's word.** Prepared 25 Dec 2026. Until then the Quiz tab on web and app is the games
page alone, exactly as before: the apps ask `feed_topics`, hear that it doesn't exist, and carry on. So the code can go out first.

| File | What people get | Touches |
|---|---|---|
| `_feed_01_quiz_feed` | The feed, search, making public quizzes, saving, following in the feed | 8 new tables, 12 functions, one job a minute (`feed-roll`); 3 new columns on `share_question_table`, 1 on `question_bank_draft_table`; `share_create_quiz` (same behaviour, its writing shared) and `bank_publish` (skips questions the feed has looked at) |

A question in the feed can never carry a prize or become a paid one (triggers `feed_no_reward`, `feed_not_paid`).

**Check it again:** `node supabase-export/dryrun/run.mjs _feed_01_quiz_feed` (applies, tests, rolls back, applies again on a copy in
memory, about 12 s). Speed with 20,000 quizzes: `node supabase-export/dryrun/feed-load.mjs`.

## Turning it on

1. Refresh the mirror, run the check, apply `_feed_01_quiz_feed.sql`, refresh the mirror again.
2. **Choose the account that posts for Academix** (service role, once): `select feed_set_official('its-username');`
3. **Fill it before people come.** Profile > Feed check (administrators): a drafted question at a time, Good or No. Five good ones in
   a subject go out as one quiz by Academix with the shield. The feed opens empty, and says so, until this is done: aim for at
   least 100 quizzes (500 good questions) over the subjects people pick first.
4. Look: `select feed_topic, count(*) from feed_quiz_table where hidden_at is null group by 1;`

**To stop:** `update feed_topic_table set active = false;` puts every Quiz tab back to the games page the next time it opens; nothing is
lost. `_feed_01_quiz_feed.rollback.sql` removes it all (quizzes people made stay, as shared quizzes); it keeps `bank_draft_feed`, so a
question the public has seen still can't become a paid one.
