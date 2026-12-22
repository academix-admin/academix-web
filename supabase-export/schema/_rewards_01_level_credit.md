# _rewards_01: level play credit; the streak's real length and reward (22 Dec 2026)

> **Applied 22 Dec 2026** (owner approved: "i approve, build and apply the rewards and practice
> migrations"). Precheck: gamify_pool_quiz, get_user_engagement and get_user_streaks matched the
> mirror; nothing of _rewards_01 existed. Dry run `DRYRUN_OK baselines=6 level=6 credit=300 next=350
> streak_max=28 streak_reward=1.5`: the top player, one level short, got one LEVEL code worth 300 valid
> 7 days, a second call paid nothing, Home's engagement read showed it and the next level's 350, and
> the streak read gave the role's 28 days and 1.5. Applied: 6 baseline rows, no credits yet, the hook in
> gamify_pool_quiz. Mirror refreshed.

ACADEMIX_PLAN 5.4h steps 3 and 4 (owner decision 22 Dec: level x 50 on reaching each level, 7 days).

| # | What | Why |
|---|---|---|
| 1 | `level_credit_table` (one row per person and level; row security on, no policies) | Each level pays once, ever |
| 2 | Baseline rows: every account above Level 1 starts at the level it is at | Only levels reached from now on pay (no back pay) |
| 3 | `apply_level_credit(user)` (service only): every level reached since the last credited one gives a `LEVEL-…` code worth level x 50, valid 7 days, any entry (no rule), not withdrawable (a redeem code). Per-person lock; idempotent | The play credit that grows with each level |
| 4 | `gamify_pool_quiz` calls it per member after each finished game, in its own block (a failure is a warning; the next game catches up) | Levels change only when a game finishes |
| 5 | `get_user_engagement` adds `user_engagement_level_credit` (level, amount, code, expiry, used, expired) and `user_engagement_next_level_credit` | Home's level card shows the credit and what the next level pays |
| 6 | `get_user_streaks` uses the role's streak length (it said 30 for everyone; claiming already used the role's) and adds `daily_streaks_reward` | "Day 2 of 28" matches what claiming counts, and shows what a full streak pays |
| 7 | Helpers: `_level_credit_rules()` (50, 7 days), `_user_level`, `_play_credit`, `_my_streak_config` | One place for the rule |

Rollback: `_rewards_01_level_credit.rollback.sql` (restores the three functions, drops the rest).
Codes already issued stay valid: play credit someone holds is never taken back.
