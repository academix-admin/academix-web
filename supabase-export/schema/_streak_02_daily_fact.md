# _streak_02: the fact of the day (22 Dec 2026)

> **Applied 22 Dec 2026** (owner approved: "Yes, apply it"). Precheck: nothing of _streak_02 existed.
> Dry run `DRYRUN_OK facts=31 today=15`, the same fact in English and French. Applied; `get_daily_fact('fr')`
> returned fact 15 in French. Mirror refreshed.

Owner, 22 Dec: "make streak, from an ordinary click, a single fact of the day... any practice, any quiz
play, or something that showed we visited the app that day counts."

| # | What | Why |
|---|---|---|
| 1 | `daily_fact_table` (number, text and topic in each language, active; row security on, no policies) | Academix's own short facts, never a quiz answer, so no game is spoiled. Edit, add, or switch off rows |
| 2 | 31 starter facts (science, space, Nigeria, geography, maths, biology, history, literature, health, technology, how we learn), English and French | One a day, in turn; the owner reviews and edits them as rows |
| 3 | `get_daily_fact(p_locale)` (anon and authenticated): today's fact, the same for everyone on a day | The streak's daily tap shows it |

Not in the database: **any visit keeps the day.** Both apps call `claim_user_streaks` once a day when
the app opens or comes back on a new day (it answers "existing" when the day is saved), and
`practice_finish` already claims. No timer.

Rollback: `_streak_02_daily_fact.rollback.sql`.
