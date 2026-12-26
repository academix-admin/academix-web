# _feed: the quiz feed (ACADEMIX_PLAN Part XI)

**Applied live 25 Dec 2026**, on the owner's word: `_feed_01`, `_feed_02`, `_marks_01`. The feed holds 56 quizzes (280 questions) by Academix,
posted as `@irek`, the only administrator. `_hosts_04_fast_page` followed on 26 Dec.

| File | What people get | Touches |
|---|---|---|
| `_feed_01_quiz_feed` | The feed, search, making public quizzes, saving, following in the feed | 8 new tables, 12 functions, one job a minute (`feed-roll`); 3 new columns on `share_question_table`, 1 on `question_bank_draft_table`; `share_create_quiz` (same behaviour, its writing shared) and `bank_publish` (skips questions the feed has looked at) |

| `_feed_02_checked_quizzes` | Quizzes written and checked for the feed; Feed check offers drafts from the practice share only | `feed_post_official` (service role only), the subject map, the check queue |
| `_marks_01_verified` | The round seal (blue person, gold business) and asking for the shield | 2 tables, `ask_at`/`ask_no_at` on `feed_quiz_table`, `verify_*`, `feed_ask_*`, `seal_on_rename`; `seal` in the feed, search, host page and shared quiz |
| `_hosts_04_fast_page` | A maker's page opens in about 0.4 s when used recently (measured signed in, 26 Dec; network included). **The first open after a quiet spell still took 5 s**, for Academix's own 25,000 questions read from disk. Next step: keep the counts ready instead of counting on each open | `host_page` rewritten, one index; same answer for every maker, compared in English and French by its test |

A question in the feed can never carry a prize or become a paid one (triggers `feed_no_reward`, `feed_not_paid`).

**Check it again:** `node supabase-export/dryrun/run.mjs _feed_01_quiz_feed` (applies, tests, rolls back, applies again on a copy in
memory, about 12 s). Speed with 20,000 quizzes: `node supabase-export/dryrun/feed-load.mjs`.

## Keeping it full

1. **Write quizzes** in `../seed/feed-quizzes.txt`, then `node seed/feed-quizzes.mjs out.sql` and run `out.sql`. This is where the 56 came from.
2. **Or check drafts:** Profile > Feed check, Good or No. Five good ones in a subject go out as one quiz. Of 135 drafts read on 25 Dec about 8 were
   wrong and many were dull, so read each one.
3. **French is empty.** The feed shows a person quizzes in their own language only (and makers they follow). It needs French quizzes.
4. **After the launch reset** the quizzes are gone: run step 1 again (it is in `LAUNCH_DAY.md`).
5. Look: `select feed_topic, count(*) from feed_quiz_table where hidden_at is null group by 1;`

## The marks

- **Round seal:** Profile > Get verified gives a code to put on their own public page; Profile > Verification checks (administrators, web) opens that
  page, and for a business the CAC register. Five asks in 30 days, 18 and over, never your own. Changing name or username ends the seal.
- **Shield:** the maker of a quiz taps "Ask Academix to check it"; it shows under Feed check > Asked for.
- Take a seal away: `select verify_remove('<user id>');` as an administrator.

**To stop:** `update feed_topic_table set active = false;` puts every Quiz tab back to the games page the next time it opens; nothing is
lost. `_feed_01_quiz_feed.rollback.sql` removes it all (quizzes people made stay, as shared quizzes); it keeps `bank_draft_feed`, so a
question the public has seen still can't become a paid one.
