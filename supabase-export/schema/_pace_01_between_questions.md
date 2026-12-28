# _pace_01: a moment between two questions, and the card's answer counts

`share_answer` used to start the next question's clock at once. It now starts 2.3 seconds later (the first question's, 1 second), so the page can show "Question 2 of 5" without taking anybody's time. Both functions also say when the clock starts (`starts_in_ms`) and what is left of it (`left_ms`).
`share_start` takes `p_first`: the answer already given on the quiz's card in the feed. It counts as question 1 and play goes on from question 2. Only for quizzes in the feed, which can never carry a reward; anywhere else it is ignored.

1. `_pace_01_between_questions.precheck.sql`: both true. 2. `_pace_01_between_questions.sql`, as one run. 3. Refresh the mirror, then push the website and app. The website that is live now keeps working with it; the new one needs it.

Back: push the older website, then `_pace_01_between_questions.rollback.sql`. Tested on a copy: `node dryrun/run.mjs _pace_01_between_questions`.
