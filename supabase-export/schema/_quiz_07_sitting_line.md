# _quiz_07: the sitting on the result (22 Dec 2026)

> **Applied 23 Dec 2026** (owner: "apply and continue"); `anon` cannot call it; a real read as the test
> account returned `Sitting.ok`, 0 today, no sitting (a fresh sign-in). Precheck:
> `my_sitting` does not exist; `_play_grant_rules` does. Dry run `DRYRUN_OK played=5 games_left=4
> coins_left=4700`. With no sitting it counted the player's finished games and showed no sitting. After a
> grant and one game it showed 4 games and 4,700 coins left. Another sign-in session saw no sitting.

ACADEMIX_PLAN 5.4d step 4. The plan said "from the missions already there", but the only mission is
"First Quiz" (no daily mission exists), so the line says what is real: games today and the sitting.

| # | What | Why |
|---|---|---|
| 1 | `my_sitting(p_locale, p_day_start)`, read-only, `authenticated` only: `{status: Sitting.ok, played_today, sitting: {games_left, coins_left, ends_at} \| null}` | One read for the end of a quiz |
| 2 | `played_today`: your pools completed since `p_day_start` (the client's local midnight, clamped to the last 36 hours; `pools_completed_at` is text, cast with a format guard) | "3 games today" in the player's own day |
| 3 | `sitting`: this sign-in session's live grant (`auth.jwt()->>'session_id'`, _quiz_05), only while games remain | "2 more without your PIN until 14:35" |

Clients: web `quiz/sitting-line.tsx` in the end-of-quiz actions; app `QuizResultPage` when opened from
the end of a quiz (`playAgainTopicId`). Both show nothing when the read fails, so they ship safely
before this is applied.

Rollback: `_quiz_07_sitting_line.rollback.sql` (drops the function).
