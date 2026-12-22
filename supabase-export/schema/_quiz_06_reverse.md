# _quiz_06: reverse questions, "pick the one that is wrong" (22 Dec 2026)

> **Applied 22 Dec 2026** (owner: "i permit"). Precheck: all four functions matched the mirror; no reverse
> type existed. Dry run `DRYRUN_OK reverse_type=5a5156b3 graded=ok`. The type was offered to the forms.
> On a question switched to reverse, picking the marked (wrong) statement was right, a true statement was
> not, and two picks were not. Live grading names the type. After apply: offered=1, live_graded,
> practice_graded. Mirror refreshed.

ACADEMIX_PLAN 5.4f measure 8 (APM "reverse questions": defeats shared answer keys).

| # | What | Why |
|---|---|---|
| 1 | `question_type_table`: `QuestionType.reverse` ("PICK THE WRONG ONE" / "TROUVER LA FAUSSE"), available | Offered to both add-question forms by `fetch_question_types` |
| 2 | Stored as one choice: at least 4 options, all true but one; the wrong statement is the one marked `is_correct` (the option to pick) | Grading, reveals and "the right answer" stay one code path |
| 3 | `submit_question_tracker` (live, paid games) and `_practice_grade` grade it as one choice | Exactly one pick, and it must be the marked one |
| 4 | `practice_public_round` / `practice_public_topics` include it | Practice serves it like the other choice types |

The clients frame it: "Pick the one that is wrong." above the options (web `quiz/answer-area.tsx`, app
`answer_area.dart`, shared by live games and practice). The add-question form says "all true but one;
mark the one that is wrong", and its mark reads "Wrong one". The AI check of a new question
(`submit_question_content`) asks only that the options contain an answer, which holds.

Not in this migration: generating a reverse version of a multiple-choice question for some players
("occasionally generated", the second half of measure 8). That needs a per-member flag on the served
question and inverted grading in the money path; it waits for enough multiple-choice questions (7 today).

Rollback: `_quiz_06_reverse.rollback.sql` restores the four functions and switches the type off (never
deletes it: questions written with it keep their foreign key).
