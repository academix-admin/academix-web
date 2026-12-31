# A quiz left half-way, and a streak past its end

1. Run `_streak_03_left_and_counted.precheck.sql`: three rows, all `ready`.
2. Run `_streak_03_left_and_counted.sql`. Any time: it takes nothing from a game being played.
3. Refresh the mirror (`node ./export-supabase.mjs`).
4. To undo: `_streak_03_left_and_counted.rollback.sql`.

Challenges between friends keep their running clock: a prize can hang on them. Paid games are not touched: they already pass over a question
that ran out and give the next one its whole time.

Checked on the local copy: `node dryrun/run.mjs _streak_03_left_and_counted`.
