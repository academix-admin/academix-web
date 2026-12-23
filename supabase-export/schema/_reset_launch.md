# _reset_launch — start clean before the public launch (D16)

Owner, 23 Dec 2026: a full reset, except the administrator account, once, right before launch. Prepared,
**not run**. It runs only on the owner's word on launch day, after these are true:

1. **Supabase is on Pro** (daily backups). Today the project is on the free plan: no backup exists, so a
   reset could not be undone.
2. A fresh backup has been taken that day, and its time written here.
3. The owner has answered the content question below.

## What the inventory found (23 Dec 2026, estimates)

| Keep (reference data) | Clear (people's activity) |
|---|---|
| age, country, language, gender, roles, role_requirements, features, engagement_levels, missions, achievements, game_mode, question_type, question_time, payment_wallet / method / details (rates and fees), question_bank_topic_table and question_bank_draft_table (the launch bank, `_bank_01`; publish its approved questions after the reset), redeem_code_rule, giveback, platform_config, daily_fact, geo_blocklist, ip_geo_cache | users (27) and their auth accounts except the administrator; pools (429), pool members (785), served questions (1,129), question and option trackers; transactions (4,311), wallet ledger (80), payment profiles (84), redeem codes (75), redeemables, play credit; streaks, missions and achievement progress, engagement progress; sessions, session locks, devices, security audit log; shared quizzes, attempts, comments, groups, rewards; reports, corrections, guardian consent, draft log, friends, followers, settings, notifications |

**Decide first (owner): the question bank.** Topics (63), topic categories (263), questions (87) and options
(181) were written by test accounts.
- Keep them, credited to Academix (the administrator), so the bank doesn't start empty; or
- clear them too, and fill the bank fresh with creators and AI drafts (R4).

The platform's own wallets (`wallet_balance_table`, 3 rows) go back to zero either way; every amount in them
is Flutterwave sandbox money.

## How it will run

- One transaction. The append-only ledger triggers are switched off for that transaction only, so the
  reset is the one recorded exception (D16); they are switched back on before COMMIT.
- A dry run first, rolled back, printing the row counts it would remove per table.
- Afterwards: the administrator signs in, the counts are checked to be zero, and the mirror is refreshed.
- Then the launch bank goes in (`_bank_02`): `SELECT bank_publish('<administrator users_id>');` publishes every
  topic that is ready (approved on its sample, or the approved questions of a topic under a full check), as
  normal approved questions in the paid bank, credited to the administrator. Run it again whenever more topics
  are approved; it never publishes a question twice, and drafts published before the reset go out again.
