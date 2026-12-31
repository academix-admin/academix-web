# When nobody answers, every entry goes back

A game that started and in which nobody answered one question used to be graded with no winner and the entries kept. Now it is
called off: every entry goes back to where it came from (coins or play credit) and everyone is told.

1. Run `_quiz_09_nobody_answered.precheck.sql`. Every row must say `ready`, and `being_played` must be 0: apply it between games.
2. Run `_quiz_09_nobody_answered.sql`.
3. Refresh the mirror (`node ./export-supabase.mjs`) and look at the hourly money check after the next hour: nothing new.
4. To undo: `_quiz_09_nobody_answered.rollback.sql`. Entries already given back stay given back.

Checked on the local copy: `node dryrun/run.mjs _quiz_09_nobody_answered` and `node dryrun/rehearse-game.mjs _quiz_09_nobody_answered`.
