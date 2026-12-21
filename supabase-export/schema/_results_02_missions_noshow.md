# _results_02 and _results_03 (prepared 21 Dec 2026, not applied)

> **Applied 21 Dec 2026** (owner approved): `_results_02` (dry run DRYRUN_OK, no-show pool tested);
> `_results_03` finished 5 of the 11 stuck pools (all from April 2025, every member already paid, 0
> coins moved); the other 6 have no members and stay as they are. `_results_04` (pipeline steps
> service-only) applied after the owner's approval. Mirror refreshed from live.

Run **after `_results_01`**. Same routine: precheck (read-only), test (rolls back, ends `DRYRUN_OK`),
then the migration, as the owner. Rollback files restore the mirror's definitions.

## _results_02: missions and achievements never lost; no points for a no-show

| Problem | Fix |
|---|---|
| `gamify_pool_quiz` sent missions, achievements and progress as fire-and-forget `async_rpc` web calls and marked the pool gamified whether or not they landed, so a failed call was lost for good (the same loss that left progress behind). | It applies missions and achievements **in its own transaction** through `apply_mission_progress` / `apply_achievements_progress` (the existing logic, unchanged), and no longer sends progress (`_results_01` computes it). |
| `update_user_mission_progress` / `update_user_achievements_progress` were callable by any signed-in user and, for a client, raised **that user's own** progress: a client could push its missions and achievements to complete and claim their rewards. No app code calls them. | Client access revoked (anon, authenticated). The internal `apply_*` functions are callable only by `service_role` and the pool pipeline. |
| `reward_pool_quiz` gave every ranked member points by place, including a member who answered no question. | **0 points** for a member with no answer in the pool. Coins and places are unchanged. |
| `gamify_pool_quiz` on a pool with no members looped over `array_length(NULL)`. | Loops zero times and marks the pool. |

**Precheck query 2** lists who runs `gamify_pool_quiz`. It must run as `postgres` or `service_role`
(a `pg_cron` job or the service key), since it now calls the internal functions directly. If it is
run any other way, say so before applying.

Missions and achievements lost in the past are **not** recounted: their requirements are event
counts with their own start dates, so a recount needs a rule per mission type. Say if you want one.

## _results_03: finish the stuck pools (recommended)

Pools that hit the 0-coin bug (`_results_01` item 2) are rewarded but never completed: the players
see no result, the quiz is missing from their history, and anyone owed a prize was never paid. **My
recommendation: finish them**, once `_results_01` is applied:

- Every member played and paid an entry. The prizes were already worked out by the reward step,
  so completing pays exactly what each was owed, no more.
- `complete_pool_quiz` is safe to run again: it skips anyone already paid, and a completed pool is
  never completed twice.
- After completion, the pay and gamify steps run on their usual schedule, so results, history,
  missions and achievements catch up on their own.

Run step 1 of `_results_03_finish_stuck_pools.sql` (read-only: the pools, members unpaid, coins
owed), check the list, then step 2 (one transaction; ends by counting what is still stuck, which
should be 0 or only pools whose members have no wallet profile).
