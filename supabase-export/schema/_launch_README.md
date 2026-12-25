# _launch: the launch polish migrations (ACADEMIX_PLAN Part X)

**Not applied yet: they wait for the owner's word.** Prepared 25 Dec 2026. Until then the apps carry on without
them: a game is found in the open list, the notifications page and the reminder switch say nothing is there yet.

| Order | File | What people get | Touches |
|---|---|---|---|
| 1 | `_launch_01_open_game` | Tonight, links and reloads open the right game at once | one new read function |
| 2 | `_launch_02_notifications` | The bell and its page: results, cancelled games, money, invites, friends | one table, 4 triggers that can never stop what they watch, a nightly clean-up |
| 3 | `_launch_03_reminders` | "Tonight's game starts in 15 minutes" | two tables, a 5-minute job. Pushes stay off until `push_sender_url` is set |
| 4 | `_launch_04_client_errors` | We see what breaks on people's screens | one table, one function anyone may call (500 different failures a day at most) |
| 5 | `_launch_05_tonight_link` | "Join me at 8pm" opens signed out | one read function for everyone |
| 6 | `_launch_06_fast_transactions` | The Payment page's list comes back quickly however many players there are | one read function rewritten; same rows, order and shape (84 calls for 14 real accounts compared on a local copy: none differ; worst 566 ms to 49 ms) |

Each has a `.test.sql` and a `.rollback.sql`. **Check them again:**
`node supabase-export/dryrun/run.mjs _launch_01_open_game _launch_02_notifications _launch_03_reminders _launch_04_client_errors _launch_05_tonight_link _launch_06_fast_transactions`
(loads this mirror into Postgres in memory; connects to nothing; about 10 seconds; needs PGlite, see `mirror-db.mjs`).

**Before applying:** refresh the mirror, run the check, then apply in order. **After:** refresh the mirror again.
Rolling back goes 6 to 1 (3 needs 2's table).
