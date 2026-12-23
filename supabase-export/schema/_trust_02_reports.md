# _trust_02: Report this answer, and fixing paid games when an answer was wrong (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "Apply it"). Post-check: RLS on, no direct table access, `anon`
> cannot report or decide, the helpers have no grants, paid selection skips paused questions; 0
> reports and 0 paused questions at apply. Live as the test account: the result showed Report this
> answer on all three questions; the server refused "Something else" with no words (`Report.need_note`)
> and a question from a game the account was not in (`Report.not_allowed`), writing nothing.
> Precheck: the three functions it replaces match the mirror (md5); the
> tables and new functions do not exist; `_play_credit`, `handle_user_payment` and `_is_examiner`
> exist. Dry run `DRYRUN_OK pool=c537e49c games=5 paid=0 total=0 credits=3 preview_total=0`.
> Payment dry run (an uphold where ranks change, rolled back): 23 settled paid games, 8 top-ups of
> 350 = 2,800, equal to the preview; the test player's balance rose 1,750 (5 games); 1 credit.

ACADEMIX_PLAN 5.4e rule 4. Owner decisions (23 Dec 2026): a settled paid game that used a wrong
answer is **re-ranked without the question, and anyone whose prize would have been higher is paid the
difference by Academix**; nobody gives anything back. An upheld report earns a **100-coin play credit,
valid 7 days**. Reports from **3 different players within 7 days** pause the question in paid games
until an administrator decides.

## What it changes

- `questions_table`: `questions_suspended_at` (paused by reports) and `questions_pulled_at` (found
  wrong). Paid selection (`get_accepted_questions`) skips both; practice (`_practice_eligible`) skips
  pulled ones.
- `answer_report_table` (one report per person per question), `question_correction_table` (one per
  upheld question, with its writer and reviewer for trust scores later), `question_correction_pay_table`
  (every top-up: old and new rank, old and new prize, amount, paid / skipped_hold / failed, transaction).
  RLS on, no grants: only the functions read or write them.
- `report_answer(p_locale, p_questions_id, p_pool_id, p_reason, p_note)`: someone who answered it (a
  member of the finished game, or in their own practice when `p_pool_id` is null); 10 a day; "Something
  else" needs words. The third player in 7 days pauses it.
- `quiz_review` adds `reported` and `pulled` per question and `corrections` (what you were paid).
- `answer_reports(p_locale)`: administrators; open reports grouped by question with the marked answer,
  explanation, source, writer and paid-game count.
- `answer_report_preview(p_locale, p_questions_id)`: the cost before deciding: games, players, total,
  and members not paid because a prize check holds or voided their prize.
- `answer_report_decide(p_locale, p_questions_id, 'uphold' | 'dismiss', p_note)`: administrators, never
  on a question they wrote, reviewed or played in a paid game. Dismiss: reports closed, the pause lifted.
  Uphold (once): pulled; each open reporter gets the play credit (`_play_credit`, source `REPORT`);
  every settled paid game re-ranked by `_correction_ranks` (rank_pool_quiz's own order, minus the
  question) and the difference paid through the same path as a released prize (`handle_user_payment`,
  `TransactionType.participation`, linked to the pool; `pools_members_paid_amount`, `pools_members_paid`
  and `pools_platform_kept` updated).

A prize belongs to a rank in the game's prize table, so the new prize is the one the member holding the
new rank was given; removing a question nobody got right changes no rank (tested).

## Limits

- Games prepared but not yet played when a question is paused still use it; they are corrected if it is
  upheld later.
- The stored ranks of settled games are not rewritten (winners keep their place and prize); the top-ups
  are recorded beside them and shown on the result.

Rollback: `_trust_02_reports.rollback.sql` restores the three functions and drops the new ones; the
tables and columns stay because they record decisions and money paid.
