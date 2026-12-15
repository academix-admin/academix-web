# Earned roles: the server change

**Status: APPLIED to production on 2026-12-15**, with the owner's explicit permission ("apply the
migrations... i permit it").
- `01_precheck.sql` matched on every point: the three function fingerprints, no name clashes, the
  buy-in switch on, and only dummy accounts.
- It also showed that live sets `search_path` on `fetch_roles` and `check_role_verification`
  outside their definitions. `CREATE OR REPLACE` would have cleared that, so 02 sets it again and
  checks it; 03 restores it too.
- `04_db_tests.sql` on live: **ALL 48 PASSED**, inside a transaction that was rolled back.
  Afterwards: 0 grants, 0 requests, 0 leftover test logins or profiles.
- The `supabase-export` mirrors are regenerated from live. The bodies from before the migration
  are frozen in `dryrun/original/`, so `03_rollback.sql` can always be rebuilt.

Plan: `ACADEMIX_PLAN.md` Part VIII §3 (decided 15 Dec 2026). Roles are earned, not bought. The
ladder, the role weights, the role pool and the payout formulas do not change. Only how a person
moves up does.

## What it changes

| Before | After |
|---|---|
| Sign-up offers every role, with its buy-in | Sign-up offers **student only** (`fetch_roles`). Old app and web builds keep working; they just offer one role. |
| A crafted sign-up could create a creator account | `check_role_verification` refuses any role that is not a sign-up role |
| A role is active once its buy-in is paid | A role is active once it is **granted**: earned (rules met), verified by staff, or invited by staff. The student and paid-buy-in rules are unchanged, so no existing account changes state. |
| Buy-ins can be started | `Features.buy_in` is off. `make_payment` checks it through `gate_check` **before** any money moves, so no buy-in can start and no money can be taken. |

New objects:
- **`role_requirements`**: for each role, how it is reached and the rules to meet. This is config: change a threshold by editing a row, not the code.
- **`role_grants`**: an append-only record of every role given, why, and by whom. Triggers refuse UPDATE, DELETE and TRUNCATE, even for the owner.
- **`role_requests`**: the queue for roles that staff verify.
- **`get_role_ladder(p_locale)`**: the caller's own ladder, with every rule shown as current value, target and whether it is met.
- **`claim_role(p_roles_id, p_note, p_locale)`**: earned roles are granted at once; verified roles are queued for staff.
- **`fetch_role_ladder_public(p_locale)`**: the ladder for anyone. It is meant for the landing and instructions pages.
- **`decide_role_request`** and **`staff_grant_role`**: staff only (`Roles.manager`, `Roles.administrator`). Staff can't decide their own request or grant themselves a role.

**Identity always comes from the JWT** (`gate_check` / `auth.uid()`). No function takes a user id from a client.

**Also hardened:** `fetch_user_activation_status` now trusts a `service_role` JWT, or an admin session with no JWT claims. Before, it trusted any session whose `session_user` was `postgres`, the same weakness the 2026-10-17 remediation fixed in `update_user_payment`. Live behaviour for apps and Lambdas is the same.

## Holding defaults (the owner sets the real numbers)

| Role | Route | Rules |
|---|---|---|
| student | sign-up | none |
| creator, translator | earned | 50 correct answers at 70%+ accuracy. This stands in for the skill test, which does not exist yet. |
| reviewer | earned | 50 approved pieces of content. The reviewer test and check-item agreement come later. |
| teacher | verified | 20 approved pieces of content, then staff check proof of teaching |
| parent, academic institution, organisation, celebrity | verified | staff check |
| academix creator, academix examiner | invited | staff only |

A rule the server doesn't recognise is never met, so a typo locks a role rather than opening it. Roles
can't be lost yet; demotion needs the quality signals (check items) that come with skill tests.

## Proven so far (no live access)

`dryrun/` builds a stand-in schema in PGlite (real Postgres compiled to WebAssembly). It includes
the three replaced functions **exactly as mirrored** in `supabase-export`. To rerun:

```
cd dryrun
npm install
python build_stub.py stub.sql
python build_rollback.py
node dryrun.mjs
```

| Step | Result |
|---|---|
| `02_migration.sql` | applies; its post-assertions pass |
| `04_db_tests.sql` | **48 of 48 pass**: access (anon, members, staff), earning, verifying, inviting, append-only history, sign-up refusal, buy-in switch, and existing accounts keeping their state |
| `02` again | refused by its pre-assertions |
| `03_rollback.sql` | restores all three functions to their mirrored md5 and switches `Features.buy_in` back on |
| `03` again | refused |
| `02` re-applied, then `04` | 48 of 48 pass |

**What the stand-in can't prove:**
- **No surprises in the real schema** (other triggers, policies or callers). Sections 1, 2, 3 and 7 of `01_precheck.sql` check this.
- **The real `gate_check`**, which also gates by region. The stand-in only returns the caller's id.
- **The real tables' required columns.** `04` fills them automatically. On live it also needs
  `auth.users` rows, because every profile points at a login, and real country and language ids,
  because Postgres re-checks every foreign key of a row updated in the same transaction that
  inserted it. Both are in the fixtures now.

## Applying it (about 15 minutes, SQL editor)

1. **Precheck.** Run `01_precheck.sql` and keep the output. If section 1's md5s differ, or anything
   else differs from its notes, stop and send the output for review.
2. **Migrate.** Run `02_migration.sql`. It is one transaction: it applies fully or not at all.
3. **Test.** Run `04_db_tests.sql`. It runs in one transaction and **rolls back**, so it leaves
   nothing behind. Because every account is dummy data, running it on production is acceptable.
   Expect `ALL 48 PASSED`.
4. **Mirror.** Tell me it's applied. I'll regenerate the `supabase-export` mirrors from the live
   functions and update the clients (next section).
5. **If anything is wrong:** run `03_rollback.sql`.
   - It restores the three functions and the buy-in switch.
   - It drops the new functions and `role_requirements`.
   - It **keeps** `role_grants` and `role_requests` under a `_rolled_back_<time>` name.
   - Anyone who earned a role keeps it in `users_table`, but it no longer counts as active.

## What changes for the apps, and what is left to do

- **Until the clients are updated:**
  - sign-up shows only the student role, on old and new builds alike;
  - the landing page and instructions page also list only the student role, because they still call `fetch_roles`;
  - the roles page still shows the old buy-in screen, but a buy-in can no longer start.
- **The client work, on web and app together** (`ACADEMIX_PLAN.md` Part VIII §9.2):
  1. `domain-types`: the ladder and claim contracts (TS and Dart). *To do.*
  2. Roles page: progress to each role from `get_role_ladder`, with a claim button and no price.
     *Web done 15 Dec* (the buy-in page is in `_unused/academix-web/roles-page-buy-in/`).
  3. Sign-up: the role step without the buy-in. *Web done 15 Dec*: it shows the base role with no price, the
     wallet picker is gone (`_unused/academix-web/signup-step5-buy-in/`), and the cache key is now `roles_v2`.
  4. Landing and instructions pages read `fetch_role_ladder_public`. *Web done 15 Dec*.
  5. Remove the buy-in wording. *Web done 15 Dec* (landing features, locked-contribution text). Past
     `TransactionType.buy_in` rows keep their "Buy In" label in the history, because they happened.
  6. Staff screens for `decide_role_request` and `staff_grant_role`, in academix-management. *To do.*
  7. The Flutter app: the same three screens. *To do.*
- Web verified 15 Dec on a production build against live data, with Playwright screenshots at 320, 390
  and 1440px in light and dark: the roles page, the claim dialog (cancelled, so nothing was claimed),
  sign-up step 5, the landing carousel, and the instructions page in English and French.
