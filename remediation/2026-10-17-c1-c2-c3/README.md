# academix-web remediation: C1, C2, C3 and the scheduler token

Prepared 17 Oct 2026 from the JIMSteps audit (now private: `_private/security/JIMSTEPS-AUDIT-2026-10-17.md`
§9). Each step runs only with your OK. This folder is untracked. The deployed authorizer v2 is
committed and merged to academix-web `main` (054e6c8), matching the live package.

| Order | What | Files | Status |
|---|---|---|---|
| 1 | **C1** Flutterwave key over plain HTTP → NAT + Elastic IP, direct HTTPS, rotate keys, retire the proxy | `c1/RUNBOOK.md` part A, `c1/make_payment-optional-proxy.patch`, `c1/netcheck/`, `c1/lambda_env.py` | Prepared; patch checked with `git apply --check`, syntax-checked |
| 1 | **H5** scheduler bearer token in CloudWatch → authorizer v2, rotate via Vault, delete old logs, set retention | `c1/RUNBOOK.md` part B, `c1/authorizer-v2/` | **B0–B3 done 17 Oct.** v2 is live: a fake token is denied, the real one allowed, neither logged. Vault has `_prev` (equal to the live token) and a new `_next`, saved to `C:\Users\ajibe\.secrets\academix\scheduler_token_next.txt`. The authorizer accepts both the current token and `_next` (B3). **B4 done 18:10 UTC:** Vault's live token is now `_next`, and `get_platform_config()` sends it. **B4a done 20:29 UTC:** the scheduler no longer logs headers (branch `chore/scheduler-v2`, 1f78b61). **B4b done:** the synthetic call on the new token got the scheduler's own 400, with no denial and no token in any log; the pool tables, the schedules and the worker were all unchanged. **B5 done:** the authorizer accepts only the new token (the old one is denied); Vault's `_prev`/`_next` copies and the token files are deleted. `chore/scheduler-v2` is merged to `main` (1f78b61). **B6 done:** the authorizer's and the scheduler's log groups deleted and recreated with 30-day retention; the old token is in no log. **B7 next, with your OK** (all log groups) |
| 1 | **Logging sweep** (part of C1, due 31 Oct): every Lambda that logs secrets or whole events | `c1/LOGGING_SWEEP.md`, `c1/logging-sweep/`, `c1/log_streams.py` | **Approved 17 Oct** (stream deletion skipped for the three payment groups). **`process_flutterwave_webhook` deployed** and verified (a synthetic event logged no header value or customer field); branch `chore/logging-sweep`. **`testF` deleted** with rule `testR` and its log group (code in `_unused/`). The other nine deploy one at a time, each with your OK |
| 2 | **C2 + C3** redirect tables readable by anon; `update_user_payment` callable by anyone | `c2c3/00`–`05`, `c2c3/TESTING.md` | Prepared; **dry-run on a stand-in schema: 17/17 pass, rollback exact**; real-schema test is yours to run (TESTING.md) |
| 3 | Live checks from now on use a SELECT-only role, not the PAT | `c2c3/00_readonly_role.sql` | Prepared (catalog-only; reads no application table) |

## Frozen 17 Oct 2026: open items for a separate session

academix-web is frozen at `main` = `4c527b8`, which matches what is deployed: authorizer v2, the
scheduler without header logging, the webhook without secret logging, and `testF` removed. Nothing
else here runs until a separate session picks it up.

| Open item | Where | State |
|---|---|---|
| Logging sweep: the other nine fixes (`leave_active_quiz_pool`, the four `submit_*`, `supabase-trigger-rpc`, `make_payment`, `academix-supabase-pool-worker`, `transaction_scheduler_worker`) | `c1/LOGGING_SWEEP.md` L1, `c1/logging-sweep/` | Prepared and approved; deploy one at a time, each with your OK |
| L3: delete old streams for the non-payment groups | `c1/LOGGING_SWEEP.md` L3, `c1/log_streams.py` | Optional: B7's retention removes them anyway (every secret line is older than 30 days) |
| B7: retention on every log group (90 days payment, 30 the rest) | `c1/RUNBOOK.md` B7 | Needs your OK; deletes older logs straight away |
| C1: Flutterwave over the Squid HTTPS CONNECT tunnel, then A7 (rotate the keys **and the webhook hash**) | `c1/RUNBOOK.md` part A | Due 31 Oct; the webhook no longer logs its hash, so A7 is safe to run |
| C2 + C3 | `c2c3/` | Parked |

Every step has a rollback, except where the action itself destroys the old state on purpose:
Flutterwave key rotation (old keys are revoked) and deleting the logs that contain the old token.
Both are marked in the runbook.

After C2/C3 is on production, JIMSteps Phase 2 step 1 starts (`jimsteps/docs/PLAN-PHASE2.md`).
