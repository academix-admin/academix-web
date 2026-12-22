# _quiz_05: PIN once per sitting, seats per device, repeated pairings (22 Dec 2026)

> **Applied 22 Dec 2026** (owner: "do that then so we ensure we are keeping pace with the plan").
> Precheck: `_integrity_score` and `integrity_holds` matched the mirror; nothing of _quiz_05 existed.
> Dry run `DRYRUN_OK grants=ok shared_score=60 flagged=1 pairs_flagged=0`. With no grant the PIN was
> asked. After a grant the same session skipped it, but another session or another person did not.
> After 5 games, or once the 30 minutes had passed, the PIN was asked again. Two seats from the same
> phone were seen; two phones on one Wi-Fi were not. The shared seat scored 60 with one flagged
> question. No pair met the pairing rule in live data. Applied; pg_cron job 8 `pairing-scan` runs daily at 02:30. Mirror refreshed.

ACADEMIX_PLAN 5.4d (PIN once per sitting) and 5.4f measure 7 (one device holding two seats, and
accounts that keep meeting).

| # | What | Why |
|---|---|---|
| 1 | `_play_grant_rules()`: `{minutes: 30, games: 5, coins: 5000}` | One place to change the sitting cap |
| 2 | `play_grant_table` + `play_grant_issue(user, session)`: after a right PIN, this sign-in session may join paid games without the PIN for 30 minutes, up to 5 games and 5,000 coins in entry fees | PIN once per sitting, not before every game |
| 3 | `play_grant_check(user, session, challenge)`: is there a live grant with games and coins left for this challenge's fee; `play_grant_record(...)`: counts a joined game against it | The join Lambda asks before skipping the PIN, and counts after |
| 4 | `seat_device_table` + `seat_record(user, pool, session)`: the IP, user agent and device name a seat joined from (from `auth.sessions` and `session_devices`) | Evidence of one device holding two seats |
| 5 | `_seat_shared(pool, user)`: another seat in the same game has the same IP **and** user agent, **and** the same device name when both are known | Never IP alone: homes and campuses share one |
| 6 | `_integrity_score` gains `shared_device`: -40, and it counts as one flagged question | With one other signal it reaches the hold rule of _quiz_04 (score under 60, 2+ questions), so people still decide |
| 7 | `pairing_flag_table` + `pairing_scan()` + pg_cron daily: two accounts in 3 or more 1v1 games in 7 days, one winning at least 80% | A sign to look at, not proof |
| 8 | `integrity_holds` returns `pairings` (the last 30 days) beside the holds | Administrators see them on Prize checks |

**Join Lambda `create_or_join_public_quiz_pool`** (deployed the same day, original kept as
`index.before-sitting-2026-12-22.mjs`): `userPin` is optional. With no PIN it calls
`play_grant_check`; if there is no grant it answers `200 PoolStatus.pinRequired` and nothing is joined
or charged. A right PIN calls `play_grant_issue`. A joined seat calls `play_grant_record` and
`seat_record` (failures there never stop the join). Web and app first try without the PIN and open the
PIN screen only on `PoolStatus.pinRequired`.

A shared device is evidence, not a block: nobody is stopped from joining.

Rollback: `_quiz_05_sitting_and_seats.rollback.sql` (unschedules the job, restores `_integrity_score`
and `integrity_holds`, drops the new functions; keeps the tables). Roll the Lambda back first, or every
join without a PIN fails on the missing functions.
