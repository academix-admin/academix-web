# _growth_01_stats — Growth for administrators

Owner, 23 Dec 2026: "every 100 person brings at least 2 ... starting from me and my team". One read so the
owner and team can watch it.

## What it adds

`growth_stats(p_days int default 30)` (1 to 365 days), `SECURITY DEFINER`, administrators only (`_is_examiner`;
anyone else gets `Growth.not_allowed`). Granted to `authenticated`, revoked from `anon`. Read-only.

| Field | Meaning |
|---|---|
| `active` | distinct people who joined a quiz pool, played practice, played or made a shared quiz in the window (guest plays excluded) |
| `new_accounts` | `users_table` rows created in the window |
| `invited` | of those, with `users_referred_id` set (came through someone's link or name) |
| `per_100` | `invited * 100 / active`, one decimal. The goal is 2 or more |
| `guests`, `guests_signed_up` | anonymous auth users created; device claim tickets used (guests who signed up and kept what they made) |
| `top` | up to 20 people who brought the most new accounts, with how many of those played a paid game |

## Files

`_growth_01_stats.sql` (apply), `.test.sql` (dry run, rolled back), `.rollback.sql` (drops the function).

## Applied

23 Dec 2026, after the dry run (`DRYRUN_OK`: 30 days, 5 active, 1 new, 0 invited, 12 guests, 3 signed up).
A non-administrator call returns `Growth.not_allowed` (checked from the browser with the test account).
Web: Profile > Growth (administrators).
