# _tell_01: "Tell us", one place for a fault, money, a question or an idea

ACADEMIX_PLAN XII.1 row 13. Help said "contact our support team" and offered only an email address.

- `tell_us`: a new message, from an account (10 a day) or a visitor (5 a day from one address, 500 a day in all). It keeps the page, the phone, and the payment it is about, only if that payment is theirs.
- `tell_us_mine`, `tell_us_more`: what I wrote and the answers, and "it is still not right", which puts it back on the team's list.
- `tell_desk`, `tell_take`, `tell_answer`: administrators only. Who has waited longest comes first; one person takes a message, and it is theirs for a day.
- An answer sends a notification (`team_answer`). A visitor is answered by email from the team's own mailbox, then the message is settled.
- Lines are added, never changed or deleted. A visitor's address is kept as a one-way mark and blanked after 7 days.

**Not applied.** It waits for the website and app pages, so nothing uses it yet. Order then: precheck (all true), `_tell_01_box.sql`, refresh the mirror, push the pages. Back: the older pages, then `.rollback.sql` (the messages are kept). Tested on a copy: `node dryrun/run.mjs _tell_01_box`.
