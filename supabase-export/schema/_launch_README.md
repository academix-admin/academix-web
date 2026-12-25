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
| 7 | `_launch_07_first_game` | A new player's first game free or cheaper. **Off when applied** | one table, a hidden 200-coin challenge (STARTER), three functions, and the invite rule (unchanged while off) |

Each has a `.test.sql` and a `.rollback.sql`. **Check them again:**
`node supabase-export/dryrun/run.mjs _launch_01_open_game _launch_02_notifications _launch_03_reminders _launch_04_client_errors _launch_05_tonight_link _launch_06_fast_transactions _launch_07_first_game _first_game_on`
(loads this mirror into Postgres in memory; connects to nothing; about 10 seconds; needs PGlite, see `mirror-db.mjs`).

**Before applying:** refresh the mirror, run the check, then apply in order. **After:** refresh the mirror again.
Rolling back goes 7 to 1 (3 needs 2's table).

## Turning on the first game

The owner's decision; the amounts and why are in ACADEMIX_PLAN X.3. After `_launch_07` is applied:

1. **Put money in the pot.** About 36,000 coins (N50,000) covers 180 free first games. As an examiner:
   `select treasury_fund(36000, 'owner', 'First games', 'promo');` An empty pot pauses the offer; nothing can go below zero.
2. **Apply `_first_game_on.sql`.** The daily game becomes STARTER (200 coins), new players see the offer, the inviter gets
   100 once the friend plays with their own coins, and the 8% kept for growth goes to the credit pots that bring players.
   A daily game already created for today keeps its old price; the next one is STARTER.
3. **To stop:** `update platform_config_table set config_value = 'off' where config_key = 'first_game';`, or
   `_first_game_on.rollback.sql` to put the prices and splits back too.

Change an amount in `platform_config_table`: `first_game_free` (200), `first_game_half` (100), `first_game_days` (3),
`first_game_daily` (30 new players a day). **After about 200 players or two weeks** run `select first_game_report();` and read
`paid_percent` for the free group: under about 30, set `first_game_free` to 100; above about 45, set `first_game_half` to 200.

