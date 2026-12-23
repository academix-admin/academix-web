# _float_01_payout_check — the payout float check, made safe (23 Dec 2026)

Flutterwave settles collections late (T+1, by 10:30 WAT for payments before midnight), so withdrawals are paid
from a pre-funded **float** in the Flutterwave payout wallet. `make_payment` asks
`check_wallet_balance_for_withdrawal` whether a withdrawal can go now, and the float alert worker tells the owner
when the float falls under its minimum (`wallet_balance_table`: NGN minimum ₦1,200, target ₦1,500).

## Found

1. The function was executable by **PUBLIC** (anyone, signed in or not) and not security definer.
2. `make_payment` passed `Number.MAX_SAFE_INTEGER` when the Flutterwave balance could not be read: a failed read
   approved the payout (fail-open on money).
3. The decision compared the raw balance with the amount. Withdrawals queued at the same time each saw the whole
   balance.

## Changed (applied 23 Dec, after the dry run)

- Service role only; security definer.
- An unknown balance (NULL) refuses with "Flutterwave balance unknown; retry later".
- The decision uses the effective float: the balance minus withdrawals **queued but not yet sent** (pending with
  no `transaction_external_id`). Sent ones are already off Flutterwave's balance and are not subtracted twice.
  The withdrawal being checked is left out when its id is passed (`p_transaction_id`, new, optional). Until the
  v4 `make_payment` passes it, the check counts it against itself, which is stricter, not looser.
- Lambda side (in the v4 port): pass NULL, not MAX_SAFE_INTEGER, when the balance read fails; pass the id.

Dry run: unknown balance refused; a large balance allowed; a small one refused; anon and authenticated lost
EXECUTE. Rollback restores the old function.

Live, 23 Dec: the NGN payout balance is ₦0 (the test ₦100 is in the collection balance until settlement), so
payouts need the float funded before launch.
