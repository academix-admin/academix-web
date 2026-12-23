# _pay_02 / _pay_02b — payment methods off until proved live on Flutterwave v4 (23 Dec 2026)

Owner: "yes but test and ensure they can be turned back on".

## Off

- `_pay_02`: eNaira (Flutterwave v4 does not offer it) and every mobile-money method (20 rows: GHS, KES, RWF,
  TZS, UGX, XAF, XOF, ZMW, top-up and withdrawal). make_payment has them on v4, but none is proved live.
- `_pay_02b`: GHS bank-transfer top-up (make_payment has no GHS bank-transfer path).

## Still on

NGN: bank-transfer top-up (one-time virtual account, proved live), USSD, OPay, bank withdrawals (proved live).

## Turning them back on

Run `_pay_02_methods_off.rollback.sql` (all 20, each with the exact switches it had) or
`_pay_02b_ghs_bank_off.rollback.sql`. To bring back only some, take their lines from the rollback file. Before
turning a currency's mobile money on, prove it once live: one top-up and one withdrawal from a real phone number
in that country, read back through the processor.

## Proof

The dry runs switched the rows off, checked the NGN methods were untouched, ran the rollback, and checked every
row was back on as before, all in a rolled-back transaction (`.test.sql`).
