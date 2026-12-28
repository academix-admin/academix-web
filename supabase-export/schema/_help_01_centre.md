# _help_01_centre: Academix's own help centre

People write to us from Help, a payment or an error page; an agent answers in a live chat; every message has a number. With the answers people can search and the state of the service. (ACADEMIX_PLAN XII.1 row 13.)

- **Everyone:** `help_public(locale)` (answers, service status, the team's faces, how long an answer takes; read through `/api/lists/help`), `tell_us(...)`.
- **The person:** `help_me()`, `tell_us_mine(after)`, `tell_thread(id, before)`, `tell_us_more(id, body, picture)`, `tell_us_sorted(id, stars)`.
- **Agents** (`help_agent_table`, chosen by an administrator): `tell_desk(state, after, find)`, `tell_take(id, on, to)`, `tell_answer(id, body, done, picture, note)`, `help_person(id)`, `help_duty(on)`, `help_agents()`.
- **Administrators:** `help_agent_save(username, name, active)`, `help_status_save(level, en, fr, id)`.

States: `open` waits for the team, `asked` waits for the person (settles by itself after 7 days), `done`. An agent sees an account only for a message they hold; email and phone partly hidden, balance only for administrators; each look is a row in `help_look_table`. Agents move no money.

Live: `tell:<id>` and the desk's secret channel carry an empty "new"; the words are always read with a check. Pictures: the private `help` store, 3 MB, 40 a day each.

The answers live in this file's `help_article_table` rows: **a change to a rule or an amount changes its answer in the same change.**

Order: precheck, the change, refresh the mirror. Back: the `.rollback.sql` (what people wrote is kept). Tested on a copy: `node dryrun/run.mjs _help_01_centre`.
