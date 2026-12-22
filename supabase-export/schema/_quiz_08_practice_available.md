# _quiz_08: is a practice round possible (23 Dec 2026)

> **Applied 23 Dec 2026** (owner: "yes...continue"); `anon` cannot call it; for the test account on
> Champions League it returns `Practice.not_enough`, and the real cancelled sheet then hid the offer. Precheck: the function does
> not exist; `_practice_eligible` does. Dry run `DRYRUN_OK rich=Practice.available poor=Practice.not_enough`.
> It agreed with practice_start on a topic where the player has 3+ questions and on one with none. A
> signed-out call got `Practice.sign_in`.

ACADEMIX_PLAN 5.4d step 6. When a pool is cancelled because nobody else came, the waiting screen
offers "Practise this topic, free". `practice_available(p_locale, p_topic_id)` (read-only,
`authenticated` only) uses practice_start's own rule, 3 questions you may practise on the topic, so the
offer is hidden when the practice page would only say "Nothing to practise here yet".

Clients hide the offer only on a clear `Practice.not_enough`; if the check cannot be read they still
offer it (the practice page explains itself), so they ship safely before this is applied.

Rollback: `_quiz_08_practice_available.rollback.sql` (drops the function).
