# _games_01_daily_game (prepared 24 Dec 2026; dry run passed; waiting for the owner's OK to apply)

Launch gate 7, no empty lobbies. Owner, 24 Dec 2026: **daily at 8pm (Nigeria time), MINI, a different topic each
day; if too few join, refund and offer practice.**

- `update_pool_status`: a public pool created with a start time in the future waits until that time instead of the
  challenge's waiting time. At the start the usual step runs: at least 6 players (MINI's minimum), the game starts;
  fewer, `cancel_pool_quiz` refunds everyone with a notice (`_quiz_02`) and the apps offer free practice (5.4d).
  Normal pools have no start time until they start, so they are unchanged (proved in the dry run: 60 s wait).
- `scheduled_game_table`: one row per day (pool, topic, challenge, start).
- `schedule_daily_game(date)`: service role. Picks the day's topic in rotation among topics with at least three
  games' worth of approved paid questions (the launch bank's topics first, in bank order), skipping one that already
  has an open MINI pool, and opens the pool for 20:00 Africa/Lagos. pg_cron `scheduled-daily-game` runs it at
  07:00 Lagos (06:00 UTC). Players who pick that topic and MINI during the day join the 8pm game.
- `get_scheduled_game(locale)`: for the apps; today's or the next game: topic, start, price, minimum, players,
  whether the caller joined, whether it started.
- Settings in `platform_config_table`: `scheduled_games` (**off** until launch, so no games on test data),
  `scheduled_game_time` (20:00), `scheduled_game_challenge` (MINI).

Turn on at launch: `UPDATE platform_config_table SET config_value = 'on' WHERE config_key = 'scheduled_games';`
then `SELECT schedule_daily_game();` for the same day if it is before 19:50.

Files: `.precheck.sql` (md5 of the live `update_pool_status`), `.test.sql` (off by default; a bank topic published
then scheduled at 20:00 Lagos and waiting until then; once a day; the app read; a normal pool unchanged; rolled
back), `.rollback.sql`.

Still to build: the "Tonight 8pm" card on the home screen, web and app, reading `get_scheduled_game` and joining
through the usual pay sheet.
