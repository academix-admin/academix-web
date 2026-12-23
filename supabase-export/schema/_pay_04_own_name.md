# _pay_04_own_name (applied 23 Dec 2026, owner: "yes their name, very strict but we have it control that we can turn it off")

Withdrawals go only to bank accounts in the person's own name.

**The switch.** `platform_config_table` row `withdraw_name_match`, value `on` (default) or `off`:

```sql
UPDATE platform_config_table SET config_value = 'off' WHERE config_key = 'withdraw_name_match';  -- rule off
UPDATE platform_config_table SET config_value = 'on'  WHERE config_key = 'withdraw_name_match';  -- rule on
```

Only the service role can read or change the table (its other policies are restrictive guards).

**The rule** (`_withdraw_name_ok`): every word of the registered name (`users_names`, two letters or more) is a
word of the bank's account name, in any order. The bank may add middle names; initials never match. Strict on
purpose: "Irekanmi Ajibewa" passes for "IREKANMI JOHNSON AJIBEWA"; "Christiana Olanike Ajibewa" fails for
"CHRISTIANA O. A.".

**Where it holds** (all three let everything through when the switch is off):

1. Saving a withdrawal account: `submit_or_update_user_profile` answers `PaymentProfile.name_mismatch`.
2. Before a withdrawal is created: `make_payment` reads the name from Flutterwave v4 and asks `withdraw_name_check`
   (service role only). `Payment.nameMismatch` or `Payment.nameUnchecked` (name unreadable); no transaction exists.
   Accounts already saved in another name are refused here.
3. Renaming: `update_user_fullname` answers `ProfileStatus.name_locked` once the person has a withdrawal account
   and the new name is not the same words (a change of case or spacing passes). Support changes names after that.

Files: `.precheck.sql` (md5 of both live functions), `.test.sql` (the rule, save, payout check, rename lock and the
switch off; rolled back), `.rollback.sql` (both old functions; drops the new ones and the switch row).
Checked on live data: the test account's account held as "Flutterwave/Oluwapelumi Ajayi" is refused; the two in
the owner's name pass.
