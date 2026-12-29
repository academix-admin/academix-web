# _tidy_01_testers (applied live 30 Dec 2026)

What the testers ran into:

- `fetch_withdraw_profiles` returns `own_name`: false for a bank account in another name while the rule is on (`_pay_04`), so the page closes it before it is picked. The withdrawal itself is still checked with the bank's own answer.
- `get_quiz_result` returns `quiz.topics_id`, so "Challenge a friend" on a past game opens that topic.
- `role_metrics` finds a person's questions by index (new `questions_reviewed_by_gin`, with the existing `questions_created_by_gin`). It opened every question twice, and the Roles page took 6 to 10 seconds. Same numbers.
- `get_category_exists`, `get_topic_exists` and `get_question_exists` answered 403 since `_lock_01` closed direct reads. They run as the owner now. They take the person from the session and answer yes or no only. (Nobody signed in could call them until `_tidy_02_titles`.)

Order: precheck (the md5s match the mirror), apply, refresh the mirror. The website works with or without it. Undo: `_tidy_01_testers.rollback.sql`.
