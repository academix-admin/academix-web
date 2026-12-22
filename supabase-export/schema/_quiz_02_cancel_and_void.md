# _quiz_02: cancel with a notice, void instead of delete, change codes only when the entry is taken (prepared 22 Dec 2026)

> **Applied 22 Dec 2026** after `_quiz_01` (owner approved). Precheck matched; the only trigger on
> `transaction_table` was the balance one. Dry run `DRYRUN_OK balance 29882.58 -> 29582.58 -> 29882.58,
> pool PoolJob.cancelled Pools.closed` (cancelled twice, returned once). Applied, checked, mirror refreshed.
>
> **Correction found while applying:** `redeem_code_table` has no `pools_id` column, yet both join
> functions (`create_or_join_public_quiz_pool`, `commit_quiz_pool_entry`) write it whenever the charge
> returned a change code. So a join paid with a code worth more than the entry **failed outright**
> (the error rolled the whole join back, change code included). The join-and-leave hole below was
> therefore reachable only on the race paths that return before that line (pool full, or gone,
> between paying and joining). With this migration no change code exists at join, the line is
> skipped, and those joins work: the change arrives when the quiz starts.

Apply **after `_quiz_01`**. Owner decision, 22 Dec 2026: a pool that does not fill is **cancelled with a
notice**, and its entries are kept as voided records, not deleted.

| # | Where | Problem | Fix |
|---|---|---|---|
| 1 | `update_pool_status` | A pool that did not fill (or whose start failed, or whose duration came out 0) was **deleted**. The player's quiz simply vanished from the app, without a word. | `cancel_pool_quiz`: the pool stays, as `PoolJob.cancelled` / `Pools.closed`. Every player's app gets the change and says "Not enough players joined. Your entry is back." |
| 2 | every path that returns an entry (leave, cancel, a full pool, a duplicate join, a pool gone before the join landed: nine places in four functions) | The pending entry row was **deleted**, so the player's record of paying and getting it back disappeared. | A `BEFORE DELETE` trigger on `transaction_table` turns deleting a pending quiz entry into marking it `TransactionStatus.failed` (voided). `update_user_balance` returns the amount on that change, exactly as it did on the delete. No caller changes. |
| 3 | `charge_user_quiz_pool` | **Money hole.** With a redeem code worth more than the entry, the change was issued as a new code **at join**. Leaving (or a pool not filling) deleted the redemption, so the original code became usable again, and the change code stayed. Join with a 1000 code on a 300 entry, leave: keep a 700 code and the 1000 code. Repeat. | The change code is issued by `complete_pool_users_charge`, when the entry is actually taken at the start. A code released on leave or cancel then gives back exactly what it covered. |

## Run it (owner)

1. **Precheck** (read-only): `_quiz_02_cancel_and_void.precheck.sql`.
   - Query 1: all four rows `matches = true` (`update_pool_status` as `_quiz_01` left it). Any false: stop.
   - Query 2: change codes from entries never taken (what the hole may have issued). For the record.
   - Query 3: other triggers on `transaction_table`; only `detect_user_transaction_to_update_balance`
     is expected. Anything else: send it back before applying.
2. **Test** (as the owner): `_quiz_02_cancel_and_void.test.sql`. It makes a throwaway pool with one
   paying member, cancels it twice, and checks the balance comes back once, the entry is kept as
   voided, and the pool reads cancelled. Ends with `DRYRUN_OK balance a -> b -> a, pool PoolJob.cancelled Pools.closed`.
3. **Apply**: `_quiz_02_cancel_and_void.sql`.
4. **Refresh the mirror** from live.

**Rollback**: `_quiz_02_cancel_and_void.rollback.sql` (back to `_quiz_01`: deletes and join-time change codes return).

## What the apps do with it (shipped with this, web and app)

- Your active quiz turns cancelled: the card goes, and a notice says "Not enough players joined. Your
  entry is back." (or "This quiz couldn't start. Your entry is back." when the pool had enough players).
- A voided entry shows in Transactions as **Returned**, not Failed.
