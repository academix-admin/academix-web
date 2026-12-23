# _trust_01: a source and a one-line explanation on every question (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "Apply as written"). Precheck: the four functions it replaces
> matched the mirror (md5), the columns and new functions did not exist yet. Dry run
> `DRYRUN_OK note=saved,locked gate=needs_note review=1 questions`. Post-check: both columns, the
> gate and the practice changes are live; `anon` cannot call quiz_review or question_set_note; the
> helper has no grants. A real read as the test account: quiz_review listed a finished game's three
> questions with its answers, and question_get_note opened its own question (no notes yet: 0 of 87).

ACADEMIX_PLAN 5.4e rule 1: "Every question carries a source (link, or book and page) and a one-line
explanation; players see the explanation after the quiz, so every game teaches."

## What it changes

- `questions_table` gets `questions_explanation jsonb` (one line per language, `{"en": "..."}`) and
  `questions_source text` (a link, or a book and page; the same in every language).
- `question_set_note(p_locale, p_questions_id, p_explanation, p_source)`: the question's writer (any
  language it was written or translated in, from `auth.uid()`) saves the note. 10 to 240 characters
  for the explanation, 4 to 300 for the source. Once the question is approved in that language,
  anything already there stays (a gap can still be filled): `Note.locked`.
- `question_get_note(p_locale, p_questions_id)`: the note as its writer sees it, and whether it can
  still change.
- `evaluate_question`: approving needs an explanation in the reviewer's language and a source;
  otherwise `approval_failure` with `reason: needs_note` (old clients read it as a refusal).
  Rejecting is unchanged.
- `get_question_evaluation`: adds `questions_explanation` (the reviewer's language only) and
  `questions_source`, so the reviewer checks the answer against them.
- `quiz_review(p_locale, p_pool_id)`: after a game is completed, a member sees each question in
  the order they were asked, what they answered, the right answer, the explanation and the source.
  Members only; `Review.not_ready` while the pool is not completed.
- `practice_answer` and `practice_public_round` add `explanation` and `source` to each answer.
- `_question_explanation(question, locale)` (internal, no grants): the player's language, else English.

All new functions are `authenticated` only; `anon` gets none.

## Existing questions

All 87 live questions have no note. The 172 approvals already given stay; the gate applies to new
approvals (1 question open, 1 reserved today). Writers add notes from their question (both apps).

Rollback: `_trust_01_explanation.rollback.sql` (restores the four functions and drops the new ones;
the columns stay so writers' notes are kept).
