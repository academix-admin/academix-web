# _phone_01_whatsapp (prepared 30 Dec 2026, NOT applied)

A phone number counts only when its owner types a 6-digit code we sent to it on WhatsApp (owner, 30 Dec: "use WhatsApp for the phone codes").

**It goes in switched off** (`phone_code_on` = `false`): everything works as before, and the phone page only saves the number.

When it is on:

- adverts, gifts, hunts, answer checks and the free first game ask for a proved number; a withdrawal is refused without one (`_withdraw_hold_guard`, error `phone_needed`);
- one number proves one account. "Already on another account" is said only after the right code, to whoever holds that phone;
- changing the number by any road undoes the proof;
- limits: one code a minute and 5 a day for a person, 5 a day to a number, 100 an hour from one address, `phone_code_daily` (2,000) for everybody; a code lasts 10 minutes and 5 tries; only its hash is kept;
- if WhatsApp refuses the last three codes, people are told so instead of being promised one. It tries again by itself 10 minutes later.

## Order

1. Precheck: the three functions match the mirror. Apply. Refresh the mirror. Only then push the website (it asks `phone_state`).
2. Turning it on, when the WhatsApp number is ready:
   1. `node academix-platform/tools/whatsapp-codes/setup.mjs create`, then the same without `create` until both languages say APPROVED;
   2. `... setup.mjs try +234...` to the owner's phone;
   3. put the key in the vault as `whatsapp_token` (`vault.create_secret`), never in a file that is committed;
   4. `phone_code_sender` = the number's id, then `phone_code_on` = `true`;
   5. one real code on the website and one in the app.

Older copies of the app do not have the phone page: people on them are told to add a number in Edit profile. They need the new app or the website.

Off again: `phone_code_on` = `false`. Undo: `_phone_01_whatsapp.rollback.sql` (the proofs are lost, no saved number is touched).

Not covered: the codes for a new PIN or password still go by email. Someone without WhatsApp cannot prove a number.
