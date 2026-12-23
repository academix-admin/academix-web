# _pay_03_profiles (applied 23 Dec 2026 with the owner's OK; precheck true, dry run passed)

Account save (`submit_or_update_user_profile`, the 6-argument overload both apps call) and method names.

1. **Lookup per method.** The existing-account lookup ignored the method: adding a USSD bank matched the user's
   bank-transfer (withdraw) account with the same bank code, flipped that row, and answered success with no USSD
   account created. Every lookup now adds `payment_method_id = p_method_id`.
2. **Saving twice is not an error.** An account already saved with the same switches answered
   `PaymentProfile.exists` (both apps: "error saving profile"). It now answers `PaymentProfile.success` with the
   account. The apps get-or-create accounts that need no details (one-time account, OPay) without a form; they
   also handle `exists` by re-reading the accounts, so they work before and after this is applied.
3. **Method names** in sentence case; the one-time-account top-up is "Bank transfer", the withdraw method "Bank account".

Files: `.precheck.sql` (md5 of the live function), `.test.sql` (reproduces the bug on the old function, then proves
the fix; rolled back), `.rollback.sql` (old function + every method row's previous name, by id).

Apply: `python q.py _pay_03_profiles.precheck.sql` (must be true), then `python q.py _pay_03_profiles.sql`,
then refresh the mirror (`python mirror_fns.py submit_or_update_user_profile`).
