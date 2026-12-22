# _quiz_03: live seat count; one question at a time from the server (22 Dec 2026)

> **Applied 22 Dec 2026** (owner approved: "i approve, build and apply _quiz_03"). Precheck: the
> submit function matched the mirror; nothing of _quiz_03 existed; pools_table had two triggers
> (scheduler hook, quiz_start_full_pool), neither touched by the backfill. Dry run `DRYRUN_OK served=1
> revealed=2 time=2.003747 second=2`: options withheld until the reading time passed, a served question
> came back until answered, the phone's 0.01 s was replaced by the server's 2.0 s, signals kept, the
> seat count went 1 → 0 on leave. Applied, checked, mirror refreshed.

ACADEMIX_PLAN 5.4f measures 1-4 (the Academix Proctoring Model in paid games), and 5.4d step 7.

| # | What | Why |
|---|---|---|
| 1 | `pools_table.pools_members_count`, kept by the `quiz_count_pool_members` trigger on every join and leave (backfilled for open, sealed and active pools) | Realtime now tells every waiting screen the moment the seats change; the 10 s count loops are gone |
| 2 | `quiz_next_question(p_locale, p_pool_id)`: the next question **without options**, in the player's own order (same questions for everyone in the pool); a served, unanswered question comes back; `reveal_in_ms` is the reading time (35 ms a character, 1.2 to 3 s); `Quiz.done` when all are answered | Question first (APM DQF): no screenshot of every question and option at the start |
| 3 | `quiz_reveal_options(p_locale, p_pools_question_id)`: the options once the reading time has passed, in the player's own order; records when they were shown; `Options.too_soon` with `wait_ms` before that | The answer clock starts on the server when the options appear |
| 4 | `submit_question_tracker`: for a question served this way, time = from options shown to the answer arriving (the phone's number is not used); more than 3 s past the limit is a miss; `signals` (an object) kept in `question_tracker_signals` | Server timing (APM); engagement signals for the integrity score (_quiz_04) |
| 5 | `pools_question_serve_table` (row security on, no policies: only these functions touch it) | When each player was served each question and shown its options |

**For one release** `authorized_quiz_pool_questions` stays, so phones on the previous app can still
play; their answers keep the held phone time (ties are still the server's, from `_quiz_01`). Remove
it, and the old path in `submit_question_tracker`, once both apps use the new flow.

Rollback: `_quiz_03_one_question.rollback.sql` (drops the new functions, table, trigger and columns;
restores the submit function).

## _quiz_03b (applied 22 Dec 2026, same approval)

Time ran out with nothing chosen: the phone has nothing valid to send, so that question would have
come back for ever. `quiz_next_question` now first records, as a miss (failed, at the full time),
any question served to the player whose time is over and that has no answer. Dry run `DRYRUN_OK
missed=Question.failed next_position=2`. Files: `_quiz_03b_missed_questions.*`.
