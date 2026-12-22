# _quiz_04: integrity score and prizes held for review (22 Dec 2026)

> **Applied 22 Dec 2026** (owner: rules "Score under 60, 2+ questions", "Administrator role only",
> "Auto-release after 72 hours"; then "Yes, apply it"). Precheck: complete_pool_quiz matched the mirror;
> nothing of _quiz_04 existed. Dry run `DRYRUN_OK score_a=20 flagged=2 b_paid=200 voided=-500
> auto_released=50`. A, who left the app and pasted on both questions (score 20, two questions), was
> held and the pool still completed. B, with one slip on one question, was paid 200. A was told the
> prize is being checked, and a player could not open the queue. One administrator's void was not
> enough, and the same person could not vote twice. A second administrator's void voided it, recorded
> as -500. A hold older than 72 hours was paid. Applied; pg_cron job 7 `integrity-release-overdue`
> runs every 15 minutes. Mirror refreshed.

ACADEMIX_PLAN 5.4f measures 5, 6 and 9 (the Academix Proctoring Model).

| # | What | Why |
|---|---|---|
| 1 | `_integrity_score(pool, user)`: 100 minus, per question, 15 for leaving the app or tab, 20 for copy or paste, 10 for a right answer faster than 0.8 s, 5 for focus lost | One number from the signals and server timing every answer already records (_quiz_03) |
| 2 | `complete_pool_quiz`: a positive prize is held (left unpaid) when the score is under 60 **and** the signals come from 2+ questions; a held prize does not stop the pool completing; a decided hold is never re-scored | APM: never one signal alone; people decide |
| 3 | `prize_hold_table` (row security on, no policies): amount, score, the evidence, status, void votes, who decided, when | The record of every hold (kept on rollback) |
| 4 | `integrity_decide(p_locale, p_hold_id, 'release' \| 'void', p_note)`: administrators only (`Roles.administrator`), never their own prize. Release pays it (one person). Void needs two different administrators, after which the prize is recorded as a failed check (negative, as complete_pool_quiz does for a failed verification) and not paid | Owner rules |
| 5 | `integrity_holds(p_locale)`: the queue for administrators, oldest first, with the evidence; `integrity_my_hold(p_locale, p_pool_id)`: your own prize's status for the result screens | Players see "Your prize is being checked" |
| 6 | `integrity_release_overdue()` + pg_cron every 15 min: a hold nobody decided in 72 hours is paid | Owner rule: an honest player never waits for ever |

Money moves only through `handle_user_payment` (release), as before; a released prize adds to the
pool's `pools_members_paid` and comes off `pools_platform_kept`.

**No account has the administrator role yet** (owner: "I'll set it myself"). Until one does, every hold is
released after 72 hours.

Not in this migration: one device or person holding two seats, and pairing checks (measure 7, the join
path); reverse questions (8); PIN once per sitting.

Rollback: `_quiz_04_integrity_holds.rollback.sql` (unschedules the job, restores complete_pool_quiz,
drops the functions; keeps the table).
