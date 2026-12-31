# Sort numbers that are always random

1. Run `_tsid_01_always_random.precheck.sql`: `ready`.
2. Run `_tsid_01_always_random.sql`, any time.
3. Refresh the mirror. To undo: `_tsid_01_always_random.rollback.sql`.

Checked: `node dryrun/run.mjs _tsid_01_always_random`.
