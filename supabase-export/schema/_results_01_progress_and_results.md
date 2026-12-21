# _results_01: points, results and progress (prepared 21 Dec 2026, not applied)

> **Applied 21 Dec 2026** (owner approved): precheck matched once the mirror was refreshed from live
> (live had gained `SET search_path TO 'public', 'extensions', 'personal'`), dry run `DRYRUN_OK
> quizzes=356 top=134 points=285850`, migration applied, mirror refreshed from live.
> **Corrected by `_results_05`:** item 4 compared the text column `pools_completed_at` to a timestamp
> without a cast, so `get_user_daily_performance` errored (Home's Last 24 hours) until the cast was
> restored the same day. The dry run had not called that function; tests for every changed function now.

**What it fixes** (found while redesigning Home; checked against the mirror in `functions/public`):

| # | Function | Problem | Effect |
|---|---|---|---|
| 1 | `get_user_engagement` (+ `update_user_engagement_progress`) | Reads `user_engagement_progress_table`, an accumulator fed by fire-and-forget `async_rpc` calls from `gamify_pool_quiz`, which marks the pool gamified whether or not the call landed. The mirror's updater also looks its row up by user **and pool**, so a new pool finds nothing and its insert is skipped (`ON CONFLICT DO NOTHING`), and the table's `pools_id` foreign key cascades, so deleting the last pool deletes the user's progress. | Level and all-time figures behind the real records. One account: 307 quizzes recorded of 356 finished, 261,067 points of 285,850. |
| 2 | `complete_pool_quiz` | A prize of 0 (or none) matched neither the pay branch (`> 0`) nor the forfeit branch (`< 0`), so the member stayed unpaid. | The pool never completes: missing from history, the last 24 hours and progress. |
| 3 | `rank_pool_quiz` (both) | Ties on correct answers are broken by total time, and a member who answered nothing has time 0. | A no-show ranks above someone who answered and got as many right (in a 1v1: takes 1st and the winner's prize). |
| 4 | `get_user_daily_performance` | "Last 24 hours" filtered on when the member **joined**. | A quiz joined yesterday and finished today is left out. |

The fix: `get_user_engagement` computes everything from `pools_members_table` for finished pools
(the history's source; only the caller's rows, `auth.uid()`; `SECURITY DEFINER` with a fixed
`search_path` so the question counts are not hidden by row security). The updater accumulates
nothing (kept for `gamify_pool_quiz`'s calls). Completion records a 0 prize as 0. Ranking puts
no-shows after members who answered, at equal correct answers. The last 24 hours count by finish.

## Run it (owner)

1. **Precheck** (read-only, `ax_readonly` is enough): `_results_01_progress_and_results.precheck.sql`.
   - Query 1: every function must show `matches = true`. **Any `false`: stop** and send back
     `pg_get_functiondef` for that function; the migration was written against the mirror and would
     otherwise overwrite a live change.
   - Queries 2 to 4 report the damage: stuck pools, pools with a no-show ranked ahead, users whose
     stored progress differs. Keep the output.
2. **Test** (as the owner): `_results_01_progress_and_results.test.sql`. It creates the functions
   inside a transaction, checks them against the records of the member with the most quizzes, and
   ends with `DRYRUN_OK ...`. That error is the pass; nothing is kept.
3. **Apply**: `_results_01_progress_and_results.sql`.
4. **Check**: open Home; the all-time figures and level now match the quiz history.
5. **Rollback** if needed: `_results_01_progress_and_results.rollback.sql` (the mirror's definitions).

## Not done by this migration (decide separately)

- **Stuck pools** (precheck query 2) stay stuck until `complete_pool_quiz` runs for them again.
  Re-running it **pays the prizes still owed** (coins, through `handle_user_payment`), so it is a
  money step for the owner: `SELECT complete_pool_quiz(pools_id) FROM pools_table WHERE
  pools_rewarded_at IS NOT NULL AND pools_completed_at IS NULL;` after reviewing the list.
- **Past rankings** with a no-show ahead (query 3) are not recomputed: prizes were paid on them.
- **Missions and achievements** still go through the same fire-and-forget `async_rpc` in
  `gamify_pool_quiz`, so they can lose updates the same way progress did. Worth the same treatment
  (computed from the records, or written in the same transaction).
- **A member who answered nothing still gets points and the 2nd prize in a 1v1** (`reward_pool_quiz`
  gives every ranked member points by rank). That is a rule, not a bug; say if it should change.
