# _hosts_03: the host page and badges (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "queue all and do", after the dry run). Dry run
> `DRYRUN_OK approved=39 plays=0 topics=30 badges=[first_question, ten_questions, trusted]`; `anon` cannot call
> it. Live (test account): Champions League's maker page showed 3 followers, 11 approved questions, Following,
> three badges and their topics.

ACADEMIX_PLAN 5.4j steps 3-4. `host_page(p_locale, p_host_id)`: the host (picture, names, username), followers
and whether you follow (the existing `users_followers_table`, toggled by `change_creator_follow_status`),
their public approved topics with question and practice counts, and **badges worked out from their record**
(nothing stored): first question (1+ approved), ten questions (10+), 100 plays (their questions answered 100+
times in games), group host (an open group of 5+ members), trusted (10+ approved and no upheld report against
them, `question_correction_table`). Opened from a topic's maker ("See their page") on both apps.

Rollback: `_hosts_03_host_page.rollback.sql`.
