# _quiz_01: fair play, and a pool that never runs broken (prepared 22 Dec 2026)

> **Applied 22 Dec 2026** (owner approved: "i approve, apply _quiz_01 and _quiz_02"). Precheck matched
> on all four functions. One pool (ead2a186, 19 Mar 2026) was closed and fully paid but kept a stale
> `pool_period` step, so the sweep skips closed pools. Dry run `DRYRUN_OK`: right answers unchanged,
> tie times from the server's clock (17 s / 9 s by the phones became 38.65 s / 15.11 s, same order).
> Applied, checked (trigger, sweep, guards), the sweep scheduled with pg_cron
> (`quiz-sweep-overdue-pools`, every minute, job 6), mirror refreshed from live.

Found while redesigning the quiz flow (ACADEMIX_PLAN §5.4c), checked against the mirror in
`functions/public` and the scheduler Lambda in `aws-export/lambda/academix-supabase-pool-scheduler`.
Owner decisions, 22 Dec 2026: **ties by the server's clock**; **a full pool starts in about 5 seconds**.

| # | Function | Problem | Effect | Fix |
|---|---|---|---|---|
| 1 | `submit_question_tracker` | `time_taken` is whatever the phone sends, and ranking breaks ties on right answers by total time. | A modified app could claim near-zero times and win every tie, and the prize. | Time held to 0..the question's limit (display only). Ties use #3. |
| 2 | `submit_question_tracker` | The play-window check names `PoolJob.pool_closed`, a job that does not exist. | Answers were accepted before play opened (during the starting countdown) and after play ended until settlement ran. | Accepted only while play is open: start reached, play period not over. |
| 3 | `submit_question_tracker`, `authorized_quiz_pool_questions` | Neither checks that the caller is a member of the pool. | Anyone signed in could read an active pool's questions by its id, and submit answers. | Members only. |
| 4 | `authorized_quiz_pool_questions` | Start time compared as **text** (`NOW()::TEXT >= pools_job_end_at::TEXT`). | Right only while both strings happen to share a format. | Compared as times. |
| 5 | `grade_pool_quiz` | Tie time = the sum of the phone's per-question times. | See #1. | Tie time = from play opening to the server receiving the member's last answer (`question_tracker_created_at`). Right answers are unchanged. |
| 6 | `update_pool_status` | `start_pools_quiz` returns 0 when it cannot start (no fair question set, or the charge failed), and the result was ignored. | The pool went to "starting" and "in play" while still open: players saw it in play, with Leave, and could never play. | A start that fails returns every entry (`delete_pool_quiz`, as for a pool that did not fill; `_quiz_02` turns this into a cancel with a notice). |
| 7 | new trigger `quiz_start_full_pool` | A full pool waited out the rest of its waiting time. | In a 1v1, both players sat idle until the timer ran out. | When a pool is sealed (full), its waiting step ends in 5 s and is scheduled again. The scheduler names each schedule uniquely and runs anything due within a minute directly; the original firing later finds the step moved on and does nothing. |
| 8 | new `quiz_sweep_overdue_pools` | Each step is scheduled once. If a step failed (`update_pool_status` swallows the error and rolls back), nothing fired again. | The pool stayed "starting" or "in play" for ever, and its players stayed stuck in it (one quiz at a time). | A sweep moves on any pool more than 90 s past its step. Safe to run any time (the step locks the pool and ignores a step that moved on). |

## Run it (owner)

1. **Precheck** (read-only): `_quiz_01_fair_play.precheck.sql`.
   - Query 1: all four rows `matches = true`. **Any false: stop** and send back `pg_get_functiondef`.
   - Queries 2 and 3 list pools stuck now, and pools that went "in play" without starting. Keep the output.
   - Query 4: is `pg_cron` installed (step 4).
2. **Test** (as the owner): `_quiz_01_fair_play.test.sql`. Re-grades the most recent finished pool by
   the server's clock, checks right answers did not change, checks a non-member gets no questions
   and cannot answer, and ends with `DRYRUN_OK pool=… before=… after=…`. That error is the pass.
3. **Apply**: `_quiz_01_fair_play.sql`.
4. **Schedule the sweep** (needs `pg_cron`; enable it under Database, Extensions if query 4 was empty):
   ```sql
   SELECT cron.schedule('quiz-sweep-overdue-pools', '* * * * *', $$SELECT public.quiz_sweep_overdue_pools()$$);
   ```
   The first run moves on the pools from precheck query 2. Each runs its usual next step: a waiting
   pool starts or is removed with entries returned; a finished one settles and pays as usual.
5. **Check**: join a 1v1 from two accounts; the quiz starts about 5 s after the second joins.
6. **Refresh the mirror** from live.

**Rollback**: `_quiz_01_fair_play.rollback.sql` (mirror definitions; trigger and sweep removed). To stop
the sweep alone: `SELECT cron.unschedule('quiz-sweep-overdue-pools');`.

## Not in this migration

- **A pool that does not fill is deleted without a word** (and its pending entry rows deleted, so
  the player's history loses the record). Owner decision, 22 Dec: cancel it with a notice and keep
  the entry as a voided record. That needs the balance trigger to return a voided entry, so it is
  `_quiz_02`, on its own.
- **Leaving** deletes the pending entry row the same way; `_quiz_02` voids it too.
- **Private scheduled pools** (`PoolJob.schedule`) are unfinished: `begin_pool_update` tests a text
  column as a boolean, and `update_pool_status` has no step after `schedule`. Nothing creates them
  today; build them properly if they are wanted.
- **Past rankings** decided by phone times are not recomputed: prizes were paid on them.
