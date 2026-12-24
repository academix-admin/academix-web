# _treasury_01_backed_credit (applied 24 Dec 2026)

Owner, 24 Dec 2026: "ensure that every play credit is backed... like loan or money systems with how money gets pumped
into economy, so we have record"; backing from **game fees + adverts + sponsors**; credit wins pay **cash, direct**.

- `credit_treasury_table`: `available` (backing not given out), `outstanding` (credit in players' hands), `waiting`
  (earned, not yet backed). `credit_treasury_ledger_table`: append-only record of every movement: **fund** (fees share,
  advert, sponsor, owner, host), **mint** (a credit given), **spend** (a credit paid a seat at settlement: its backing
  goes into the prize pot), **expire** (unused part back), **void** (unused part of a pre-treasury credit).
- Hooks are triggers on rows that already change; no reward path or money function was edited:
  new credit rows (mint / derived for entry amounts and change / host for group rewards / **waiting and inactive when
  there is no backing**, released oldest first when money comes in, with at least 7 days left); a credit seat going
  pending to success (spend, the part that paid the seat); `pools_ledger_written_at` set (fund: `treasury_fee_share`,
  0.20 of Academix's kept fee); pg_cron `treasury-expire` 01:30 UTC.
- `treasury_fund(amount, advert|sponsor|owner, note)` and `treasury_overview(days)` for administrators.
- `play_credit_summary` gives `waiting` and `waiting_total`; waiting credits are never listed as expired.
- Pre-treasury credits acknowledged once ("opening_legacy", 1,214 test coins): already used or expired ones closed;
  their later expiry voids, never becomes backing.
- At launch the reset clears both treasury tables; **the owner seeds the treasury** with `treasury_fund(..., 'owner')`
  so welcome and early rewards are backed from day one, and fees, adverts and sponsors keep it filled.
