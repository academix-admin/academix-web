# _rwanda_01 and _rwanda_02: Rwanda plays the free parts only

The clearance we have is for Nigeria (ACADEMIX_PLAN XII.3). The owner's word, 28 Dec 2026: money off in Rwanda until a lawyer there says yes.

- `_rwanda_01_free_only`: games with an entry (`Features.quiz_taking`, which every live game goes through, the free first game too) and adding money (`Features.top_up`). Live since 28 Dec. The quiz feed, shared challenges, practice, signing up and rewards are not behind these and stay open.
- `_rwanda_02_no_withdraw`: withdrawing. By itself because 4 of the 15 people registered there hold money (28 Dec), and it would be locked in. **Not applied:** the owner chose to leave withdrawals on so they can take it out (28 Dec).

The country is where the person is now (their internet address), then where they registered. Order: precheck, the change, refresh the mirror. Back: the `.rollback.sql` of each. Tested on a copy: `node dryrun/run.mjs _rwanda_01_free_only _rwanda_02_no_withdraw`.
