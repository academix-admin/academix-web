# _results_06: close the reward minting hole (prepared 21 Dec 2026, not applied)

**Problem.** `create_reward_redeem_code`, `create_user_redeem_code` and `reward_user` could be called by
any signed-in user. They pinned the user to `auth.uid()`, but the **amount** (or the reward id) came from
the caller, so anyone could mint themselves a redeem code of any value and spend it on quiz entry.

**Fix.**
- Those three become internal: executable by `service_role` and by owner-run functions only.
- Their real callers (`claim_user_streaks`, `claim_user_mission`, `claim_user_achievements`) run as
  owner (`SECURITY DEFINER`, same search_path). They still take the user from `auth.uid()` /
  `gate_check`, and they now refuse guests themselves, because row security no longer applies inside
  them. Claims are no longer callable with the anon key.
- `charge_user_quiz_pool` runs as owner, so it can still issue the change code when a redeem code is
  worth more than the entry. It already forced `auth.uid()` for clients.

**Order.**
1. `_results_06_reward_minting.precheck.sql`: all four rows must show `matches = true`.
2. `_results_06_reward_minting.test.sql`: must fail with `DRYRUN_OK ...`. It runs the migration, then,
   as a real user, takes a streak to its maximum and checks that the claim issues the code. It also
   checks that all three internal functions are refused and that a mission claim still runs. Nothing
   is kept.
3. `_results_06_reward_minting.sql`.
4. Refresh the mirror (the three claims, charge_user_quiz_pool).

Rollback: `_results_06_reward_minting.rollback.sql` (re-opens the hole).
