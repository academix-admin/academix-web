# _tidy_02_titles (prepared 30 Dec 2026, not applied)

Two corrections to what went live on 30 Dec.

- 31 of the 383 quizzes made by `_feed_fill(8)` had their title cut at 72 letters, mid-word: "Nigerian Government and Constitution: Constitutional Amendments in Niger". A title that is too long now keeps its part alone, whole ("Constitutional Amendments in Nigeria"); the 31 are renamed the same way and are still found by their subject.
- `_tidy_01` let `get_category_exists` and `get_topic_exists` read as the owner, but nobody signed in could call them, so "this name is taken" never showed while typing (saving was still refused). Signed-in people may call them now; visitors may not. `get_question_exists` has no caller and stays closed.

Order: precheck (`_feed_fill` matches the mirror), apply, refresh the mirror. Undo: `_tidy_02_titles.rollback.sql` (the whole titles stay).
