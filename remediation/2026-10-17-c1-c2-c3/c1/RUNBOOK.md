# C1 runbook: Flutterwave egress, key rotation, proxy removal, scheduler token

Prepared 17 Oct 2026 for your approval. **Nothing here has been run.** Findings: `jimsteps/docs/AUDIT.md`
§9 C1 (Flutterwave key over plain HTTP) and H5 (scheduler bearer token in CloudWatch).

Two independent parts. Do **A** in one low-traffic window (about 90 minutes, plus a week before the
proxy is terminated). **B** can go before or after A.

| Part | Steps | Live effect | Reversible? |
|---|---|---|---|
| A. Flutterwave | A0 discovery · A1 network · A2 whitelist · A3 netcheck · A4 code · A5 direct HTTPS · A6 VPC · **A7 rotate keys** · A8 retire proxy | `make_payment` moves into a VPC and calls Flutterwave directly over HTTPS from a fixed IP; every Flutterwave key is replaced | Every step until A7. **A7 can't be undone** (old keys are revoked); it is fix-forward |
| B. Scheduler token | B0 check · B1 authorizer v2 · B2 new token in Vault · B3 Lambda accepts it · B4 Vault switches · B4a scheduler stops logging the token · B4b synthetic call · B5 promote · B6 delete old logs · B7 log retention | Pool scheduling keeps working throughout | Every step until B6. **B6 and B7 delete logs for good** |

**Conventions.** PowerShell. `$R = "eu-north-1"`. Run from `academix-web\aws-export\`, with
`$KIT = "..\remediation\2026-10-17-c1-c2-c3\c1"`. Secrets go in `C:\secrets\academix\` (or anywhere
**outside every repository**). `lambda_env.py` never prints a value; values go in by file. Write the
resource IDs you create to `$IDS = "C:\secrets\academix\c1-ids.txt"` (not secret, but rollback needs
them after the session ends).

---

## Part A: Flutterwave

> **Superseded 17 Oct, redesign parked (due 31 Oct).** You chose an HTTPS `CONNECT` tunnel through the
> existing EC2 instance instead of NAT: Squid with a password, `https-proxy-agent` in `make_payment`,
> TLS end to end, the proxy locked to our Lambda, then the key rotation. Findings so far:
> - **Only transfers use the relay.** The Flutterwave SDK honours its third constructor argument
>   only if it is a string (`flutterwave-node-v3` 1.4.1, `lib/rave.base.js:18`), and `make_payment`
>   passes an object, so charges and every other SDK call already go straight to
>   `https://api.flutterwave.com`. Only `creditFlow` (`index.mjs:2695`, POST /v3/transfers) sends
>   the key through the plain-HTTP relay. A0 must confirm the SDK version in `flutterwave_layer:1`.
> - **"Locked to our Lambda"** can't be a network rule alone: Lambda outside a VPC calls out from
>   changing AWS addresses. The lock is the proxy password, plus a Squid ACL allowing only
>   `CONNECT api.flutterwave.com:443`, plus TLS to the proxy itself (a self-signed cert pinned in
>   the Lambda, so the password can't be sniffed). Optional extra layer: the 41 AWS eu-north-1 EC2
>   ranges as a prefix list on the security group, verified by a real transfer.
> - `https-proxy-agent` latest is 9.1.0. It isn't in a layer, so it would be bundled into
>   `make_payment/code/node_modules`.
>
> The NAT-based steps below are kept for reference only. Don't run them.

### Why this design
`make_payment` sends the secret key to a proxy at a bare EC2 IP over `http://` (all SDK calls,
`index.mjs:1820`, and transfers, `:2695`). The proxy exists because Flutterwave whitelists the
caller's IP for transfers. A NAT gateway with an Elastic IP gives a fixed IP with TLS end to end, so
the proxy can go. Only `make_payment` uses the proxy (checked: the other seven Flutterwave Lambdas
call `api.flutterwave.com` directly), so only `make_payment` moves into the VPC.
**Cost:** one NAT gateway + one Elastic IP, roughly $35–40 a month plus data. (Alternative: an HTTPS
`CONNECT` tunnel on the existing instance. Cheaper, but it keeps a server to patch. Not chosen.)

### A0. Discovery (read-only)
```powershell
$R = "eu-north-1"; $KIT = "..\remediation\2026-10-17-c1-c2-c3\c1"; $IDS = "C:\secrets\academix\c1-ids.txt"
aws sts get-caller-identity --query Account --output text            # expect 495599741675

# 1. Local code must equal live code before patching it.
./export-aws.ps1
git -C .. diff --stat -- aws-export/lambda/make_payment/code aws-export/lambda/supabase-authorization-checker/code
#    expect NO output. If anything differs, stop: live and git disagree.

# 2. The default VPC and its subnets
$VPC = aws ec2 describe-vpcs --region $R --filters Name=isDefault,Values=true --query "Vpcs[0].VpcId" --output text
aws ec2 describe-subnets --region $R --filters Name=vpc-id,Values=$VPC --query "Subnets[].[SubnetId,AvailabilityZone,CidrBlock,MapPublicIpOnLaunch]" --output table
#    expect a VPC id (not "None"), public subnets in eu-north-1a/b/c, and 172.31.128.0/20 and
#    172.31.144.0/20 NOT in use. If either is taken, pick two free /20s and use them in A1.

# 3. The proxy instance (prints scheme and host only)
python $KIT\lambda_env.py host make_payment FLUTTERWAVE_PROXY_URL      # expect http://<ip>
$PROXY_IP = "<the ip printed above>"
aws ec2 describe-instances --region $R --filters "Name=ip-address,Values=$PROXY_IP" --query "Reservations[].Instances[].[InstanceId,State.Name,InstanceType,SecurityGroups[0].GroupId]" --output table
Add-Content $IDS "PROXY_IP=$PROXY_IP"

# 4. No aliases or versions hide a function from an env change
foreach ($f in "make_payment","currency_rate_updater","flutterwave_reconciler","get_account_name","get_bank_from_flutterwave","process_fluttewave_to_supabase_hook_message","refresh_transaction","transaction_scheduler_worker") {
  "$f aliases: " + (aws lambda list-aliases --region $R --function-name $f --query "Aliases[].Name" --output text) }
#    expect every line empty. If any alias exists, stop: API Gateway may invoke a version.
```

### A1. Network (no effect on traffic)
```powershell
$PUB = aws ec2 describe-subnets --region $R --filters Name=vpc-id,Values=$VPC Name=availability-zone,Values=eu-north-1a Name=map-public-ip-on-launch,Values=true --query "Subnets[0].SubnetId" --output text
$PRIV_A = aws ec2 create-subnet --region $R --vpc-id $VPC --cidr-block 172.31.128.0/20 --availability-zone eu-north-1a --tag-specifications 'ResourceType=subnet,Tags=[{Key=Name,Value=ax-lambda-private-a}]' --query Subnet.SubnetId --output text
$PRIV_B = aws ec2 create-subnet --region $R --vpc-id $VPC --cidr-block 172.31.144.0/20 --availability-zone eu-north-1b --tag-specifications 'ResourceType=subnet,Tags=[{Key=Name,Value=ax-lambda-private-b}]' --query Subnet.SubnetId --output text
$EIP = aws ec2 allocate-address --region $R --domain vpc --tag-specifications 'ResourceType=elastic-ip,Tags=[{Key=Name,Value=ax-flutterwave-egress}]' --query AllocationId --output text
$EIP_IP = aws ec2 describe-addresses --region $R --allocation-ids $EIP --query "Addresses[0].PublicIp" --output text
$NAT = aws ec2 create-nat-gateway --region $R --subnet-id $PUB --allocation-id $EIP --tag-specifications 'ResourceType=natgateway,Tags=[{Key=Name,Value=ax-lambda-nat}]' --query NatGateway.NatGatewayId --output text
aws ec2 wait nat-gateway-available --region $R --nat-gateway-ids $NAT
$RT = aws ec2 create-route-table --region $R --vpc-id $VPC --tag-specifications 'ResourceType=route-table,Tags=[{Key=Name,Value=ax-lambda-private}]' --query RouteTable.RouteTableId --output text
aws ec2 create-route --region $R --route-table-id $RT --destination-cidr-block 0.0.0.0/0 --nat-gateway-id $NAT
$ASSOC_A = aws ec2 associate-route-table --region $R --route-table-id $RT --subnet-id $PRIV_A --query AssociationId --output text
$ASSOC_B = aws ec2 associate-route-table --region $R --route-table-id $RT --subnet-id $PRIV_B --query AssociationId --output text
$SG = aws ec2 create-security-group --region $R --vpc-id $VPC --group-name ax-make-payment-egress --description "make_payment: outbound HTTPS only" --query GroupId --output text
aws ec2 revoke-security-group-egress --region $R --group-id $SG --ip-permissions 'IpProtocol=-1,IpRanges=[{CidrIp=0.0.0.0/0}]'
aws ec2 authorize-security-group-egress --region $R --group-id $SG --ip-permissions 'IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=0.0.0.0/0}]'
aws iam attach-role-policy --role-name make_payment-role-tsl45end --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole
"VPC=$VPC","PUB=$PUB","PRIV_A=$PRIV_A","PRIV_B=$PRIV_B","EIP=$EIP","EIP_IP=$EIP_IP","NAT=$NAT","RT=$RT","ASSOC_A=$ASSOC_A","ASSOC_B=$ASSOC_B","SG=$SG" | Add-Content $IDS
```
Outbound 443 only: Supabase, Flutterwave and the AWS APIs `make_payment` uses (Scheduler, Lambda,
SQS) are all HTTPS. DNS goes to the VPC resolver, which security groups don't filter. The old proxy
was plain HTTP, so A5 removes the proxy before A6 moves the function into the VPC.

**Rollback A1** (in this order):
```powershell
aws ec2 disassociate-route-table --region $R --association-id $ASSOC_A; aws ec2 disassociate-route-table --region $R --association-id $ASSOC_B
aws ec2 delete-route-table --region $R --route-table-id $RT
aws ec2 delete-nat-gateway --region $R --nat-gateway-id $NAT; aws ec2 wait nat-gateway-deleted --region $R --nat-gateway-ids $NAT
aws ec2 release-address --region $R --allocation-id $EIP
aws ec2 delete-subnet --region $R --subnet-id $PRIV_A; aws ec2 delete-subnet --region $R --subnet-id $PRIV_B
aws ec2 delete-security-group --region $R --group-id $SG
aws iam detach-role-policy --role-name make_payment-role-tsl45end --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole
```

### A2. Whitelist the new IP at Flutterwave (you, in the dashboard)
Add `$EIP_IP` to the API IP whitelist. **Keep the proxy's IP** until A8.
Rollback: remove `$EIP_IP`.

### A3. Prove the path before using it
```powershell
Compress-Archive -Path $KIT\netcheck\index.mjs -DestinationPath $env:TEMP\netcheck.zip -Force
$ROLE = aws lambda get-function-configuration --region $R --function-name make_payment --query Role --output text
$SUPA = python $KIT\lambda_env.py host make_payment SUPABASE_URL
aws lambda create-function --region $R --function-name ax-netcheck-temp --runtime nodejs22.x --handler index.handler --role $ROLE --timeout 30 --zip-file fileb://$env:TEMP\netcheck.zip --vpc-config "SubnetIds=$PRIV_A,$PRIV_B,SecurityGroupIds=$SG" --environment "Variables={SUPABASE_URL=$SUPA}"
aws lambda wait function-active-v2 --region $R --function-name ax-netcheck-temp
aws lambda invoke --region $R --function-name ax-netcheck-temp $env:TEMP\netcheck-out.json; Get-Content $env:TEMP\netcheck-out.json
aws lambda delete-function --region $R --function-name ax-netcheck-temp
```
**Expect:** `egressIp` = `$EIP_IP`; `flutterwave` = 401; `supabase` = 401; `awsApi` = `ok (495599741675)`.
Anything "unreachable" means stop and run Rollback A1. The function holds no secrets and is deleted.

### A4. Deploy the patched code (behaviour unchanged while the proxy variable is set)
`make_payment-optional-proxy.patch` makes `FLUTTERWAVE_PROXY_URL` optional. Without it the function
calls `https://api.flutterwave.com` directly. With it set, nothing changes. (Today, removing the
variable would crash every cold start: it's in the required-variable guard at `index.mjs:1803`.)
```powershell
$url = aws lambda get-function --region $R --function-name make_payment --query Code.Location --output text
Invoke-WebRequest $url -OutFile C:\secrets\academix\make_payment.before-c1.zip           # backup for rollback
git -C .. apply remediation/2026-10-17-c1-c2-c3/c1/make_payment-optional-proxy.patch
node --check lambda/make_payment/code/index.mjs
./deploy.ps1 make_payment
'{"body":"{\"transactionId\":\"00000000-0000-0000-0000-000000000000\",\"transactionSecuredHashKey\":\"probe\"}"}' | Set-Content -Encoding ascii $env:TEMP\probe.json
aws lambda invoke --region $R --function-name make_payment --payload fileb://$env:TEMP\probe.json $env:TEMP\probe-out.json; Get-Content $env:TEMP\probe-out.json
```
**Expect** statusCode 400, "Transaction not eligible for retry". The probe goes down the
credit-retry path with an id that doesn't exist: `get_transaction_for_credit_retry` returns
`{"error": 1}` before its only `UPDATE`, so nothing changes. It proves the function starts and
reaches Supabase.
**Rollback A4:** `aws lambda update-function-code --region $R --function-name make_payment --zip-file fileb://C:\secrets\academix\make_payment.before-c1.zip` and `git -C .. checkout -- aws-export/lambda/make_payment/code/index.mjs`.

### A5 + A6. Direct HTTPS, then into the VPC (back to back, about a minute)
Order matters. The new security group allows only 443, so inside the VPC the old HTTP proxy is
unreachable. Moving into the VPC first would fail **every** payment until the variable is gone.
Removing the variable first means only transfers (the IP-checked call) can be refused, and only for
the seconds until the VPC change lands.
```powershell
# A5: stop using the proxy (direct HTTPS from Lambda's own IPs for a moment)
python $KIT\lambda_env.py unset make_payment FLUTTERWAVE_PROXY_URL --save-to C:\secrets\academix\proxy_url.txt
# A6: egress from the Elastic IP
aws lambda update-function-configuration --region $R --function-name make_payment --vpc-config "SubnetIds=$PRIV_A,$PRIV_B,SecurityGroupIds=$SG"
aws lambda wait function-updated-v2 --region $R --function-name make_payment
aws lambda invoke --region $R --function-name make_payment --payload fileb://$env:TEMP\probe.json $env:TEMP\probe-out.json; Get-Content $env:TEMP\probe-out.json
```
**Expect** the same 400 as A4. Then **you**:
1. Make a ₦100 top-up in the app (bank transfer or USSD) and see it credited.
2. Make the smallest possible withdrawal to your own account. This is the call Flutterwave
   IP-checks.
3. In CloudWatch for `make_payment`: no `Proxy request failed`, and no Flutterwave IP or
   authorization error.

**Rollback A5+A6** (VPC out first, then the proxy back, for the same reason in reverse):
```powershell
aws lambda update-function-configuration --region $R --function-name make_payment --vpc-config "SubnetIds=[],SecurityGroupIds=[]"
aws lambda wait function-updated-v2 --region $R --function-name make_payment
python $KIT\lambda_env.py set make_payment FLUTTERWAVE_PROXY_URL --from-file C:\secrets\academix\proxy_url.txt
```

### A7. Rotate the Flutterwave keys (only after A6 is verified)
Assume the old keys stop working the moment new ones are generated. Have this terminal open in
`aws-export` with `$KIT` set before you start, so step 2 runs within a minute of step 1.

1. Flutterwave dashboard → Settings → API keys → generate new keys. Paste each into its own file:
   `C:\secrets\academix\fw_secret.txt`, `fw_public.txt`, `fw_encryption.txt`.
2. Dry run, then for real:
```powershell
$K = "--secret-file C:\secrets\academix\fw_secret.txt --public-file C:\secrets\academix\fw_public.txt --encryption-file C:\secrets\academix\fw_encryption.txt".Split(" ")
python $KIT\lambda_env.py rotate-flutterwave --dry-run @K      # expect the 8 functions listed above
python $KIT\lambda_env.py rotate-flutterwave @K                # updates each, then verifies all by sha256
```
3. Probe `make_payment` as in A4, make another ₦100 top-up, and watch CloudWatch for an hour for
   Flutterwave authorization errors in any of the 8 functions.
4. Check nothing else holds a Flutterwave key: Vercel env for academix-web, `academix-web\.env.local`,
   and the app. The audit found none, but confirm in the Vercel dashboard.
5. Move the three values into your password manager and delete the files.

**Rollback A7: none.** The old keys are revoked. If something fails, fix forward: rerun
`rotate-flutterwave` with the correct files. A function missed by the list can be set with
`lambda_env.py set FN VAR --from-file`.

*Optional, recommended (AUDIT H3):* rotate the webhook secret hash the same way: dashboard →
Webhooks → new secret hash, then
`lambda_env.py set flutterwave-hook-authorizer FLUTTERWAVE_SECRET_HASH --from-file …` and
`lambda_env.py set transaction_scheduler_worker FLUTTERWAVE_WEBHOOK_HASH --from-file …`. Webhooks
sent in the seconds between the two changes are refused and retried by Flutterwave.

### A8. Retire the proxy
```powershell
$PROXY_ID = "<InstanceId from A0>"
aws ec2 stop-instances --region $R --instance-ids $PROXY_ID
```
Remove the proxy IP from the Flutterwave whitelist. **Wait 7 days of normal payments**, then:
```powershell
aws ec2 describe-addresses --region $R --filters "Name=instance-id,Values=$PROXY_ID" --query "Addresses[].AllocationId" --output text   # its Elastic IP, if any
aws ec2 terminate-instances --region $R --instance-ids $PROXY_ID      # its disk may hold logs with the old key
aws ec2 release-address --region $R --allocation-id <allocation id above, if any>
```
**Rollback A8 (before terminating):** `aws ec2 start-instances --region $R --instance-ids $PROXY_ID`,
re-add its IP at Flutterwave, then Rollback A5+A6. After termination, no rollback; nothing needs one.

---

## Part B: scheduler bearer token

The token is held in two places that must agree: the authorizer's env `BEARER_TOKEN` (bare token),
and Vault `platform_scheduler_bearer_token`, which `update_pool_status` sends verbatim as the
`Authorization` header (`update_pool_status.sql:25,123`). So Vault holds `Bearer <token>`. v2 of the
authorizer accepts a second token during the change, so the scheduler is never refused. The new token
is generated **inside** Postgres and shown once; no SQL in this runbook contains a secret literal, so
nothing lands in the SQL editor's saved history.

### B0. Checks (run these even if Part A hasn't been done)
```powershell
$R = "eu-north-1"; $KIT = "..\remediation\2026-10-17-c1-c2-c3\c1"
aws sts get-caller-identity --query Account --output text            # expect 495599741675
./export-aws.ps1
git -C .. diff --stat -- aws-export/lambda/supabase-authorization-checker/code
#   expect NO output (local code = live code). If it differs, stop.
python $KIT\lambda_env.py keys supabase-authorization-checker          # expect exactly: BEARER_TOKEN
```
Then the stored format (SQL editor, shows no secret):
```sql
select name, left(decrypted_secret, 7) = 'Bearer ' as has_bearer_prefix, length(decrypted_secret) as len
from vault.decrypted_secrets where name = 'platform_scheduler_bearer_token';
```
**Expect** `has_bearer_prefix = true`. If false, stop: the format differs from what this runbook
assumes.

### B1. Deploy authorizer v2 (no token logging, constant-time, two-token window)
```powershell
$url = aws lambda get-function --region $R --function-name supabase-authorization-checker --query Code.Location --output text
Invoke-WebRequest $url -OutFile C:\secrets\academix\authorizer.before-b1.zip
Copy-Item $KIT\authorizer-v2\index.mjs lambda\supabase-authorization-checker\code\index.mjs
./deploy.ps1 supabase-authorization-checker
python $KIT\lambda_env.py probe-authorizer
```
**Expect** "authorizer says Deny for a made-up token; token does not appear in the authorizer log".
(Never run `probe-authorizer` against v1: it logs the expected token.)
**Rollback B1:** `aws lambda update-function-code --region $R --function-name supabase-authorization-checker --zip-file fileb://C:\secrets\academix\authorizer.before-b1.zip`. This brings back token logging.

### B2. Make the new token in Vault (SQL editor)
```sql
select vault.create_secret(
  (select decrypted_secret from vault.decrypted_secrets where name = 'platform_scheduler_bearer_token'),
  'platform_scheduler_bearer_token_prev', 'C1 runbook B: rollback copy, delete at B5');
select vault.create_secret('Bearer ' || encode(extensions.gen_random_bytes(32), 'hex'),
  'platform_scheduler_bearer_token_next', 'C1 runbook B: new token, promoted at B4');
select substr(decrypted_secret, 8) as copy_this_into_the_file
from vault.decrypted_secrets where name = 'platform_scheduler_bearer_token_next';
```
Paste the value into `C:\secrets\academix\scheduler_token_next.txt`.
**Rollback B2:** `delete from vault.secrets where name in ('platform_scheduler_bearer_token_prev','platform_scheduler_bearer_token_next');`

### B3. The authorizer accepts the new token too
```powershell
python $KIT\lambda_env.py set supabase-authorization-checker BEARER_TOKEN_NEXT --from-file C:\secrets\academix\scheduler_token_next.txt
python $KIT\lambda_env.py probe-authorizer --token-file C:\secrets\academix\scheduler_token_next.txt   # expect Allow, not in log
```
**Rollback B3:** `python $KIT\lambda_env.py unset supabase-authorization-checker BEARER_TOKEN_NEXT --save-to $env:TEMP\discard.txt`

### B4. Postgres starts sending the new token (SQL editor)
```sql
select vault.update_secret(
  (select id from vault.secrets where name = 'platform_scheduler_bearer_token'),
  (select decrypted_secret from vault.decrypted_secrets where name = 'platform_scheduler_bearer_token_next'));
```
**Verify** after the next pool is scheduled: the scheduler's calls succeed.
```sql
select created, status_code from net._http_response order by created desc limit 10;   -- expect 200s
```
Also check that the `academix-supabase-pool-scheduler` Invocations metric continues.
**Rollback B4:** the same `update_secret` with `platform_scheduler_bearer_token_prev` as the source.

### B4a. The scheduler stops logging the token (added 17 Oct, for your approval)
Found during B4: `academix-supabase-pool-scheduler` logs the whole API Gateway event
(`console.log("Received Event", event)`), headers included. Its log group (retention: never) holds
**3,882 lines with the bearer token** (Feb 2025 – 14 Aug 2026). Every call on the new token would
write it there too, so this goes in **before any new-token traffic**, synthetic or real.
`scheduler-v2/index.mjs` changes only that line: it logs the request id, source IP and body
(pools_id, execution time, task), never the headers.
```powershell
$url = aws lambda get-function --region $R --function-name academix-supabase-pool-scheduler --query Code.Location --output text
Invoke-WebRequest $url -OutFile C:\secrets\academix\pool-scheduler.before-b4a.zip
# Check the live index.mjs equals git before replacing it (line endings aside), as in B0.
Copy-Item $KIT\scheduler-v2\index.mjs lambda\academix-supabase-pool-scheduler\code\index.mjs
./deploy.ps1 academix-supabase-pool-scheduler
```
**Rollback B4a:** `aws lambda update-function-code --region $R --function-name academix-supabase-pool-scheduler --zip-file fileb://C:\secrets\academix\pool-scheduler.before-b4a.zip` (this brings back token logging).

### B4b. One synthetic call on the new token (option A, approved 17 Oct)
From Postgres, through pg_net, with `get_platform_config()`'s URL and token, a body whose `record`
has no pool fields. The scheduler answers 400 "Missing required record" and does nothing: no
schedule, no worker call, no row. **Confirm:** that 400 body in `net._http_response` (a denial would
be API Gateway's 403, before the Lambda), no "Denied" line in the authorizer's log, and the
scheduler's log showing the request arrived and nothing was scheduled, **with no `Bearer` in it**.

### B5. Promote and clean up
```powershell
python $KIT\lambda_env.py set supabase-authorization-checker BEARER_TOKEN --from-file C:\secrets\academix\scheduler_token_next.txt
python $KIT\lambda_env.py unset supabase-authorization-checker BEARER_TOKEN_NEXT --save-to $env:TEMP\discard.txt
python $KIT\lambda_env.py probe-authorizer --token-file C:\secrets\academix\scheduler_token_next.txt   # expect Allow
python $KIT\lambda_env.py probe-authorizer                                                           # expect Deny
Remove-Item C:\secrets\academix\scheduler_token_next.txt, $env:TEMP\discard.txt
```
```sql
delete from vault.secrets where name in ('platform_scheduler_bearer_token_prev', 'platform_scheduler_bearer_token_next');
```
The old token is now dead everywhere.

### B6. Delete the logs that contain the old token (irreversible)
Deleting and recreating the log group removes every stream at once:
```powershell
aws logs delete-log-group --region $R --log-group-name /aws/lambda/supabase-authorization-checker
aws logs create-log-group --region $R --log-group-name /aws/lambda/supabase-authorization-checker
aws logs put-retention-policy --region $R --log-group-name /aws/lambda/supabase-authorization-checker --retention-in-days 30
```
No rollback by design. (The token in those logs is already dead after B5; this removes it anyway.)

**Extended 17 Oct, for your approval:** the same three commands for
`/aws/lambda/academix-supabase-pool-scheduler`, which holds 3,882 lines with the old token (B4a).

**Found at the same time, and handled separately:** the other Lambdas that log secrets or whole
events are covered in `LOGGING_SWEEP.md` (part of the C1 work), including the Flutterwave webhook
hash, which must stop being logged before A7 rotates it.

### B7. Retention on every log group (irreversible for logs older than the setting)
**Numbers approved 17 Oct:** 90 days for the payment Lambdas (disputes), 30 for everything else.
Setting retention deletes everything older straight away. Logs with PII shouldn't live forever
(AUDIT M3). **Every log group in the account, not only Lambda's** (your instruction, 17 Oct): on
17 Oct that is 31 groups in eu-north-1 (30 Lambda plus `/aws/apigateway/welcome`), every one set to
"never expire"; no other region has any. All the secret lines found in the logging sweep
(`LOGGING_SWEEP.md`) are older than these windows except the authorizer's, which B6 deletes, so
B7 also clears them.
```powershell
$PAYMENT = "make_payment","process_flutterwave_webhook","process_fluttewave_to_supabase_hook_message","refresh_transaction","transaction_scheduler_worker","flutterwave_reconciler","flutterwave-hook-authorizer"
$groups = aws logs describe-log-groups --region $R --query "logGroups[].logGroupName" --output text
foreach ($g in $groups.Split()) {
  $days = if ($PAYMENT -contains $g.Split("/")[-1]) { 90 } else { 30 }
  aws logs put-retention-policy --region $R --log-group-name $g --retention-in-days $days
  "$g -> $days days"
}
```
Rollback: `aws logs delete-retention-policy --log-group-name …` stops future deletion, but logs
already deleted are gone.

**Afterwards:** check that no group is left at "never", and repeat this check whenever a new
Lambda is created (its log group starts at "never"):
```powershell
aws logs describe-log-groups --region $R --query "logGroups[?retentionInDays==null].logGroupName" --output text   # expect nothing
```

---

## After both parts
- Re-run `./export-aws.ps1`. **It writes the new keys into the local `config.json` files again.**
  Consider changing `export-aws.ps1` to redact `Environment.Variables` (AUDIT §10).
- Commit the patched `make_payment` and the v2 authorizer to academix-web.
- Next, from the audit: move Lambda secrets into Secrets Manager (H8), add a DLQ and longer retention
  to the webhook queue (H1).
