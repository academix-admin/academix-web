# Testing the C2/C3 migration

## What is already proven (17 Oct, no live access)

`dryrun/` builds a stand-in of the objects the migration touches (Supabase-like roles, `auth.uid()` /
`auth.jwt()`, the redirect and transaction tables with the policies and grants read live, and the four
functions exactly as mirrored) in PGlite, real Postgres compiled to WebAssembly. Then:

| Run | Result |
|---|---|
| `04_db_tests.sql` **before** 02 | 9 of 17 fail: every hole reproduces (anon and users read both redirect tables, call `consume_redirect`, call `update_user_payment`) |
| `02_migration.sql` | applies; its post-assertions pass |
| `04_db_tests.sql` after 02 | **17 of 17 pass**, including the guard refusing a signed-in user after a simulated SECURITY DEFINER conversion with EXECUTE granted back |
| `02` a second time | refused by its pre-assertions (it never applies twice) |
| `03_rollback.sql` | restores the original state; `update_user_payment`'s body md5 is back to `6542831f…` |
| `02` again after the rollback | applies; 17 of 17 pass |

The dry run found a real weakness, now fixed: a guard copied from academix's existing pattern
(`session_user IN ('service_role','postgres')`) passed anyone whose session belonged to `postgres`.
The guard now requires a `service_role` JWT, or a direct session with **no** JWT claims as an admin
role.

To rerun it: `cd dryrun`, `npm install`, `python build_stub.py stub.sql`, `node dryrun.mjs`.

**What the stand-in can't prove:** that the real schema has no surprises (other policies, a trigger, a
caller), and that a top-up still credits a balance through the real trigger. That's what the steps
below are for.

## Why not a Supabase branch

academix-web is on the **Free plan** (ACADEMIX_PLAN Q43: Pro-only features return HTTP 402), and
branching is a paid feature. Branches are also built from a project's **migration history**, and
academix-web has none: its schema lives only in the live database. So the "branch" here is a local
Supabase stack restored from a dump of production's schema. A real staging project is ACADEMIX_PLAN
Q21; when it exists, run these same files there.

## The real-schema test (you run it; about 30 minutes)

**Prerequisites.**
- **Docker engine.** Docker Desktop is installed, but its service is stopped and WSL isn't installed
  on this machine. Docker Desktop needs WSL 2 (`wsl --install`, admin, then a reboot) or Hyper-V.
  That's a system change, so it's yours to make.
- The Supabase CLI runs through `npx supabase@2.121.0` (nothing global).
- Python 3.

**T1. Read-only role on production** (once): apply `00_readonly_role.sql` in the SQL editor. Store the
password it prints in `C:\secrets\academix\ax_readonly.env` as `PGPASSWORD=<value>`.

*Connecting as ax_readonly:* Dashboard → Connect → **Session pooler** gives the host. The user is
`ax_readonly.iewqfmkngcgayxbbnpiz`.
```powershell
docker run --rm --env-file C:\secrets\academix\ax_readonly.env -v "${PWD}:/sql" postgres:17-alpine `
  psql "host=<pooler host> port=5432 dbname=postgres user=ax_readonly.iewqfmkngcgayxbbnpiz sslmode=require" -f /sql/01_precheck.sql
```

**T2. Schema dump** (once, with **your** database password, because a dump needs table locks that
the read-only role deliberately can't take). Store the output outside the repo:
```powershell
npx supabase@2.121.0 db dump --db-url "<session pooler connection string, postgres user>" --schema public,personal -f C:\secrets\academix\schema.sql
```

**T3. Local stack.** In a scratch folder outside every repository:
```powershell
npx supabase@2.121.0 init        # then set [db] major_version = 15 in supabase\config.toml (production is 15)
npx supabase@2.121.0 start
$DB = (docker ps --format "{{.Names}}" | Select-String supabase_db_).ToString()
Get-Content C:\secrets\academix\schema.sql -Raw | docker exec -i $DB psql -U supabase_admin -d postgres
```
Some errors about objects the local stack lacks are expected. These must load: the four functions,
both redirect tables, `transaction_table` with its `detect_user_transaction_to_update_balance`
trigger, and `personal.users_balance_table`.

**T4. Database tests** (`$PKG` = this folder):
```powershell
function Run($f) { Get-Content "$PKG\$f" -Raw | docker exec -i $DB psql -U supabase_admin -d postgres }
Run 01_precheck.sql     # expect the same before-state as production
Run 04_db_tests.sql     # expect 9 FAILED of 17: the holes reproduce on the real schema
Run 02_migration.sql    # expect COMMIT
Run 04_db_tests.sql     # expect ALL 17 PASSED
Run 04b_topup_test.sql  # expect B1-B3 PASS: the service-role call still credits 1000 through the real trigger
```

**T5. HTTP tests through the local API** (as the apps reach it). Create a test user in Studio
(<http://127.0.0.1:54323> → Authentication → Add user, email + password, auto-confirm), then give it a
profile row and the link rows (FK checks off for these inserts only):
```sql
SET session_replication_role = replica;
INSERT INTO public.users_table (users_id, users_username, users_names, users_email, users_dob, users_sex,
  roles_id, country_id, language_id, users_phone, users_login_type)
SELECT id, 'local_tester', 'Local Tester', email, '1990-01-01', 'x', gen_random_uuid(), gen_random_uuid(),
       gen_random_uuid(), '+000', 'UserLoginType.email' FROM auth.users WHERE email = '<the test email>';
INSERT INTO public.redirect_link_table (redirect_link_id, redirect_link_value)
VALUES ('redirect', 'http://localhost:3000/r'), ('topup', 'http://localhost:3000/topup') ON CONFLICT DO NOTHING;
SET session_replication_role = origin;
```
Put `SUPABASE_URL=http://127.0.0.1:54321`, the local `ANON_KEY` and `SERVICE_ROLE_KEY` (printed by
`supabase start`), `TEST_EMAIL` and `TEST_PASSWORD` in `C:\secrets\academix\c2c3-local.env`, then:
```powershell
python $PKG\05_http_tests.py --env C:\secrets\academix\c2c3-local.env      # expect every case PASS
```

**T6. Rollback rehearsal:** `Run 03_rollback.sql`, then `Run 04_db_tests.sql` (expect 9 FAILED
again), then `Run 02_migration.sql` and `Run 04_db_tests.sql` (expect 17 PASSED).

Send me the outputs of T4–T6 if anything differs from the expectations above.

## Production (you apply it, after review)

1. `01_precheck.sql` as ax_readonly. **Save the output**: it is what `03_rollback.sql` restores.
2. `02_migration.sql` in the SQL editor. It is one transaction: either everything applies or nothing does.
3. `05_http_tests.py --env C:\secrets\academix\c2c3-prod.env --no-writes`, then without `--no-writes`.
   Use an ordinary test account you control, never a staff one. The full run creates and consumes one
   redirect row.
4. Real-world smoke test: in the app, Payment → Top up (the app creates a redirect consumer, the
   web consumes it), then complete a ₦100 top-up and see it credited. That's the Lambdas' service-role
   call through the new guard.
5. For the next hour, watch CloudWatch for `update_user_payment RPC error` and the web logs for
   `/api/consume-redirect` errors.
6. If anything breaks: `03_rollback.sql` (it re-opens C2/C3), and send me what failed.

## Not in this migration (follow-ups)

- `consume_redirect` compares expiry timestamps **as text** (`NOW()::TEXT > expiresAt`). It works only
  while both sides keep the same format. Fix it when the function is next touched.
- `/api/consume-redirect` still hand-signs a Supabase JWT with no `session_id` (AUDIT C2 fix, second
  half). This migration closes the read path to consume ids; replacing the token minting is a web
  change.
