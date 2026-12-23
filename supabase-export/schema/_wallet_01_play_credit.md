# _wallet_01: play credit as one balance; entries pay themselves (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "Apply it"). Post-check: the trigger is on; `anon` cannot read play
> credit; the helpers and tables have no grants; 3 players held 1,214 of live play credit at apply.
> **Real entry, nothing mocked (test account):** 600 credit and 15,314.27 balance before; joined a 300
> entry through the join Lambda: credit 300, balance unchanged; the game was cancelled (nobody else
> came): credit back to 600, balance unchanged.
> Precheck: the two functions it replaces match the mirror (md5); the
> tables do not exist; `redeemable_table` has no triggers yet. Dry run
> `DRYRUN_OK price=300 credit_before=400 after_entry=100 back=0 part_tx=t`: a 300 entry paid wholly
> from 400 of credit (the soonest-expiring credit used first, no balance taken); leaving gave all of it
> back, and a credit that expired while held came back with 24 hours; the entry code could not be
> reused; with only 100 of credit an entry took 100 from credit and 200 from the balance.

ACADEMIX_PLAN 5.4i. Owner decisions (23 Dec 2026): play credit is used for entries **automatically,
with a switch**; credit that **expires while a refund is on its way comes back with 24 hours**;
existing unused codes **move into play credit**, each keeping its expiry.

## How it works

- **Play credit** is every code issued to the player (level, streak, invite, report, change, vouchers
  claimed), each with its own expiry, minus what entries are holding (`_play_credit_lots`). Existing
  unused codes are part of it from the first moment: nothing is copied. Codes with winning rules (2
  today) stay out, so their rules still apply; global codes (no owner) stay out.
- **Joining:** when no code is chosen and the switch is on, `charge_user_quiz_pool` asks
  `_play_credit_entry_code` for up to the entry price: credits soonest-expiry first, a credit can pay
  part, one hold per credit used, all made into one hidden entry code (`redeem_code_source = 'ENTRY'`).
  The rest of the charge is unchanged: the entry code is used as a code, the balance pays the rest.
- **Leaving, a cancelled game, a failed join, a deleted pool** already release a code's use by deleting
  its `redeemable_table` row; the new trigger `play_credit_release` then returns the holds and closes
  the entry code. **Settling** marks the use a success, so the holds stay spent.
- A credit that expired while an entry held it is live for 24 hours after it comes back.
- An entry code works only in the call that made it; a credit partly in use cannot be used whole the
  old way; neither appears in the old code picker (`get_users_redeem_code`).
- `play_credit_summary(p_locale)` (the Payment page) and `play_credit_set_auto(p_on)` (the switch);
  `authenticated` only. Winnings go to the balance as before.

Rollback: `_wallet_01_play_credit.rollback.sql` restores the two functions and drops the trigger and new
functions; the tables stay. Entry codes already in use still settle or release as ordinary codes.
