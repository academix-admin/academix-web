# _open_01_what_is_open: the screens offer only what is open

The switches in `features_table` refuse a game, a top up or a withdrawal when somebody tries. This says it before they try, for the free test launch (ACADEMIX_PLAN XII.5) and for a country where only the free parts are open (Rwanda).

- `what_is_open(country)`: `games`, `add`, `out` for the person asking, by the same country, age and gender rules as the service. Visitors get one answer for all (`/api/lists/open`, kept a minute).
- `open_tell_me(on)`: "Tell me when paid games open", for accounts of 18 and over. How many asked is the honest test of whether people would pay: `SELECT count(*) FROM open_wait_table`.
- `_open_tell()`: run by us on opening day, after the switches: one notice to everyone who asked and for whom it is open.

Changes no switch. Order: precheck, the change, refresh the mirror. Tested on a copy: `node dryrun/run.mjs _open_01_what_is_open`.
