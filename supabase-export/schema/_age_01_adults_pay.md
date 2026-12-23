# _age_01_adults_pay — paid entry, top-up and withdraw are 18+ (D8)

Launch gate §6.2: cash play is for adults, from the date of birth on the server, never a client value.

## Found (23 Dec 2026)

- `features_table.age_control` allowed ages 5 to 17 for `Features.top_up`, `Features.withdraw` and
  `Features.academix_quiz_payment`, in every locale.
- `charge_user_quiz_pool` never looked at age.
- So a child's account could top up, pay an entry and withdraw.

## Change

1. `charge_user_quiz_pool`: an entry with a price above 0 returns `Payment.adults_only` unless
   `_share_is_adult(user)` (the date of birth reads as 18 or over). Free entries are unchanged.
2. `features_table`: for those three features, every age key under 18 is set to `value: false` in every
   locale (`default`, `en`, `fr`). 18 and over are unchanged. Free play, practice, groups and shared quizzes
   are untouched.

Clients: web `join-words.ts` and the app's `qjFailure` say "Paid entries are for 18 and over. Practice and
group quizzes are free." Top-up and withdraw already show "not available on your account" when a feature is off.

## Files

`.sql` (apply), `.precheck.sql` (the live charge function must match the mirror), `.test.sql` (dry run,
rolled back), `.rollback.sql` (the old function, ages back to true).

## Dry run (23 Dec)

`DRYRUN_OK`. Age 15 refused a paid entry; 18 and a day went on to the normal checks
(`Payment.insufficient_balance`); top-up off at 15, withdraw off at 17 (fr), top-up on at 18, free play on at 12.

## Applied

23 Dec 2026, with the owner's OK. Checked live: the three features are off for 5 to 17 in every locale
and on at 18; the charge function holds the check. 5 of 27 accounts are under 18.
