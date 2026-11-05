# Logging sweep: no secrets in Lambda logs (part of the C1 work, due 31 Oct)

**Prepared 17 Oct 2026, for your approval. Nothing here has been applied.** Each step runs only with
your OK. Run from `academix-web\aws-export\`, PowerShell, `$R = "eu-north-1"`,
`$KIT = "..\remediation\2026-10-17-c1-c2-c3\c1"`.

## What was found (17 Oct)

All 31 log groups were set to "never expire". Every log group in the account was searched (Logs
Insights) for bearer tokens, JWTs, API keys, the Flutterwave secret key prefix and the webhook
`verif-hash`. Only counts and token *claims* (role, expiry) were read; no value was printed.

| Lambda | What it logs | Lines | Still logging today? | Risk |
|---|---|---|---|---|
| `academix-supabase-pool-scheduler` | whole event, incl. the scheduler bearer token | 3,882 | **No**: fixed at B4a | Old token; dies at B5 |
| `supabase-authorization-checker` | v1 logged both tokens | 4 | No: fixed at B1 | Old token; B6 deletes |
| `process_flutterwave_webhook` | whole event (incl. **`verif-hash`**, the webhook secret) and the raw webhook body (customer details) | 28 | **Yes** | **High**: the secret is valid until rotated |
| `flutterwave-hook-authorizer` | one old line with the `verif-hash` value (May 2025, earlier code) | 1 | No | Same secret |
| `supabase-trigger-rpc` | whole event, the request **headers** (the anon key) and the RPC response body | 27 | **Yes** (unused since Apr 2025) | Low: the anon key is public by design |
| `leave_active_quiz_pool` | whole event (users' JWTs) | 185 | **Yes** | Low: all expired |
| `submit_category_content` / `_question_` / `_topic_` / `sumit_group_content` | whole event (users' JWTs) | 162 / 159 / 58 / 102 | **Yes** | Low: all expired |
| `create_or_join_public_quiz_pool` | users' JWTs, earlier code | 1,121 | No (last Dec 2025) | Low: all expired |
| `supabase_flutter_authorizer` | users' JWTs, earlier code | 3,321 | No (last 27 Jul 2026) | Low: all expired |
| `make_payment` | users' JWTs, earlier code; today it logs Flutterwave's whole transfer response (account details) | 49 | PII: **yes** | Low (tokens expired); PII |
| `testF` | whole event | 1 | Yes, if ever invoked | A test function |
| `academix-supabase-pool-worker`, `transaction_scheduler_worker` | whole event (pool id / payment reference, amount) | – | Yes | No secret; logs more than it needs |

Every user JWT found has expired. **No service-role key was found anywhere.**

## L1. Stop the logging (the fixes are prepared)

`logging-sweep/<function>/index.mjs` holds each fixed file, and `logging-sweep/logging-sweep.patch`
shows all 26 changed lines. Each change touches only log lines. Each now logs the request id, the
source IP, and non-secret fields: pool id and task; payment reference and event type; Flutterwave
event type and id; status codes.

| Function | Change |
|---|---|
| `process_flutterwave_webhook` | the event → request id + source IP; the raw body → event type + id. The formatted data (id, amount, currency, status, reference) stays |
| `leave_active_quiz_pool`, the four `submit_*` | the event → request id + source IP |
| `supabase-trigger-rpc` | drops the event, the headers, the args and the response body; keeps the URI and the status |
| `make_payment` | Flutterwave transfer response → status code, status and transfer id |
| `academix-supabase-pool-worker` | the event → `pools_id`, `previous_task` |
| `transaction_scheduler_worker` | the event → reference and event type |

For each function, in this order: the webhook first (it must be done before A7), then the rest.
```powershell
$fn = "process_flutterwave_webhook"
$url = aws lambda get-function --region $R --function-name $fn --query Code.Location --output text
Invoke-WebRequest $url -OutFile "C:\secrets\academix\$fn.before-l1.zip"
# Check the live package is only index.mjs and equals git (line endings aside), as for B4a. If not, stop.
Copy-Item "$KIT\logging-sweep\$fn\index.mjs" "lambda\$fn\code\index.mjs"
./deploy.ps1 $fn
$deployedAt = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")   # note it for L3
```
**Check:** the function's next invocation logs no `Bearer`, `eyJ`, `apikey` or `verif-hash`.
**Rollback L1:** `aws lambda update-function-code --region $R --function-name $fn --zip-file fileb://C:\secrets\academix\$fn.before-l1.zip`.
Then commit the deployed files on a branch, so git matches production.

`testF`: if it has no trigger and no recent invocations, delete the function and its log group, and
move its code to the project-root `_unused/` with a MANIFEST row. Otherwise give it the same
one-line fix.
```powershell
aws lambda get-policy --region $R --function-name testF                      # expect: no resource policy
aws lambda list-event-source-mappings --region $R --function-name testF      # expect: empty
```

## L2. Rotate the webhook hash with the keys (C1, A7)

The `verif-hash` in the logs is the live webhook secret. It is rotated at **A7**, together with the
Flutterwave keys, and **only after L1 has deployed the webhook fix**. Otherwise the new hash is
logged on the first webhook. In A7, set the new secret hash in the Flutterwave dashboard and in
`flutterwave-hook-authorizer`'s `FLUTTERWAVE_SECRET_HASH` (by file, `lambda_env.py set … --from-file`).
Then send a test webhook and confirm it is verified and that no log line holds it.

## L3. Delete the old streams (irreversible)

After L1 (and L2 for the Flutterwave groups), delete each affected group's streams that ended
before that function's fix was deployed. Streams written by the fixed code are kept.
`log_streams.py` is a dry run unless `--apply`:
```powershell
python $KIT\log_streams.py plan  /aws/lambda/$fn --before $deployedAt           # count first
python $KIT\log_streams.py purge /aws/lambda/$fn --before $deployedAt --apply   # then delete
```
The groups: every row in the table above except the pool worker and `transaction_scheduler_worker`.
For the groups whose code was already fixed (`create_or_join_public_quiz_pool`,
`supabase_flutter_authorizer`, `flutterwave-hook-authorizer`), use the moment you run it as
`--before`.

**Payment groups** (`make_payment`, `process_flutterwave_webhook`, `flutterwave-hook-authorizer`):
deleting their old streams also removes the dispute trail older than the fix. Every secret line in
them is older than B7's 90 days anyway, so **B7 alone removes them**. Recommended: skip L3 for these
three and let B7 do it.

No rollback by design.

## Order with part B

B4a and B4b are done. Then B5 (your OK), B6 (authorizer + scheduler groups), L1 → L2/A7 → L3, and
finally B7 (retention on all 31 groups).
