# _quiz_04p: practice (22 Dec 2026)

> **Applied 22 Dec 2026** (owner approved: "i approve, build and apply the rewards and practice
> migrations"). Precheck: get_accepted_questions matched the mirror; nothing of _quiz_04p existed. Dry
> run `DRYRUN_OK paid_on_topic_before=10 paid_after=0 round=5 next_pos=2 finish=50
> streak=StreaksReward.existing stats_rounds=1 public=Practice.ready public_q=10 public_topics=1`. A
> topic's questions marked practice dropped out of paid selection, and could not be put back. A round
> served with no answer leaking, marked a right answer right, refused a second answer, moved on, marked
> a wrong one with the right answer shown, and finished at 50% with the streak kept. Stats counted it. A
> signed-out caller could not start a stored round, and got a public round with its answers. Applied:
> 87 questions paid, 0 practice. Mirror refreshed.

ACADEMIX_PLAN 5.4g steps 5, 6, 7 and 9 (owner decisions 22 Dec: streaks only; a separate practice
bank that never goes back to paid; public practice solo, nothing stored).

| # | What | Why |
|---|---|---|
| 1 | `questions_table.questions_bank` (`paid` / `practice`, default `paid`); the `quiz_bank_one_way` trigger refuses practice → paid | The practice bank, and the owner's rule that a practice question never returns to paid games |
| 2 | `get_accepted_questions` (paid selection) takes only `paid` questions | Paid games never meet a practice question |
| 3 | `practice_round_table`, `practice_answer_table` (row security on, no policies) | Account practice rounds, timed by the server |
| 4 | What an account may practise (`_practice_eligible`): the practice bank, plus questions already theirs, which paid selection already keeps from them for good (ones they wrote or reviewed, ones they got right in a finished game) | Practice with real questions from day one without exposing any question someone could still meet in a paid game |
| 5 | `practice_start` (3 to 10 questions; `Practice.not_enough` under 3; 60 rounds a day), `practice_next` (question and options together, own order; a question past its time is a miss), `practice_answer` (right or wrong at once, the right answer shown; graded exactly as paid answers; server time, more than 3 s late is a miss; signals kept), `practice_finish` (score, accuracy, speed, best run; keeps the daily streak alive through `claim_user_streaks`) | Solo practice with the competition feel, nothing that pays except the streak |
| 6 | `practice_stats`: rounds, accuracy, average speed, best run, this week, strongest topics (5+ answers) | "How you are doing" for accounts |
| 7 | `practice_public_topics`, `practice_public_round` (anon and guests): practice-bank questions only, types the device can mark, with the right options so the device marks them; nothing written | Public practice without an account |
| 8 | `practice_mark_question`: a contributor marks their own question practice-only (one way, no earnings); staff tools (service) any question | Practice-only contributions |

**The practice bank starts empty.** Every topic has 10 questions or fewer and paid games need 8 to 10
per player, so moving any to practice now would break paid play. Public practice (and the floating
button) show only once a topic has 3 practice questions, from contributors marking questions
practice-only or Academix adding practice questions. Accounts can practise straight away on questions
already theirs.

Not in this migration: practice **with people** (free pools on the same screens). It needs common
practice questions (the bank) and a change to the join Lambda; it follows once the bank has questions.

Rollback: `_quiz_04p_practice.rollback.sql` (restores paid selection, drops the practice functions and
tables; keeps the bank column and trigger unless the commented line is run, since dropping them would
let practice questions back into paid games).
