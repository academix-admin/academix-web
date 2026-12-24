# _games_02_side_by_side (applied 24 Dec 2026)

Owner, 24 Dec 2026: "with the scheduled game or normal game, both are there and each can start whenever based on each
and also still use the seal and parallel already used", and "for the same topic a player can join a schedule or
normal and when joined any, cannot join another topic or another pool".

- The one-open-pool rule now covers **normal** pools only (`pools_starting_at IS NULL`); scheduled pools are outside it.
  A normal game and the 8pm game of the same topic run side by side; each starts on its own rules.
- **Sealing for both.** A full normal pool starts in about 5 s and the next players open a new one, as before. A full
  scheduled pool waits for its start and opens a sibling pool for the same start (`quiz_start_full_pool`), linked to the
  day's game.
- `update_pool_status` is back to `_games_01`: normal pools never inherit 8pm (`_games_01b` had made them).
- `create_or_join_public_quiz_pool`: the engage path's fallback lookup is for normal pools only; a scheduled pool is
  joined by its id (the apps send `poolsId`). **One game at a time** is unchanged: a member of any open, sealed or
  active pool is refused another (`PoolStatus.this_active` / `other_active`), whichever kind it is.
- `fetch_public_quizzes` lists scheduled pools still waiting too, so the 8pm game shows in Quiz beside normal games.
- `get_scheduled_game` gives `open_pools_id`; Home's Tonight card joins only that pool.
- **Fixed a regression from `_games_01b`:** `pools_starting_at` is text, and its guard compared it with a timestamp;
  the error was swallowed and full normal pools stopped starting early (they waited their usual time). Cast now; the
  dry run proves a full normal pool starts in about 5 s again.
