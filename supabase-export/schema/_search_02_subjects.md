# _search_02_subjects (prepared 29 Dec 2026, not applied)

"An accountant cannot even just put accounting" (owner). Search and the feed knew a quiz's family (Money), not its subject (Financial Accounting).

- `subject_table`: every practice subject, its names in both languages and the everyday words people type for it. `_find_subjects(text)` finds them, also when nearly spelled ("acounting", "ICAN", "accountant").
- `feed_search` answers with the subjects' topics as well as quizzes; `practice_public_topics` finds a topic the same way.
- `feed_next` learns the exact subject from answers, skips, likes and practice rounds. An interest fades over weeks, and what they are into now counts extra.
- `feed_public(locale, page, about)`: one subject's cards, for a visitor's phone that keeps answering it. Nothing about the visitor is sent or stored.
- `feed_public_quiz(code, locale, question)`: a shared question opens on that question.
- `_feed_fill(n)`: official quizzes made from free practice questions a person has read, up to `n` a subject. Never a paid question.

Order: precheck, apply, `SELECT _feed_fill(8)`, refresh the mirror, then `_games_03`. The website works before and after it. Undo: `_search_02_subjects.rollback.sql` (quizzes already made stay).
