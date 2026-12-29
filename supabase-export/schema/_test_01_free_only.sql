-- _test_01_free_only: the free test launch (ACADEMIX_PLAN XII.5). Games with an entry and adding money are off everywhere until the lawyer's answers
-- are in writing (XII.1 rows 2 and 11). Withdrawing stays on: people who hold money can still take it out. The services ask these switches
-- themselves, so nobody gets round the page; the website and the app show "Paid games open soon". Play credit stops running out meanwhile.
-- Features.buy_in was already off before this (28 Dec), so it is left alone both ways.
-- Opening day: _test_01_free_only.rollback.sql, then SELECT _open_tell(); tells everybody who asked.
BEGIN;
UPDATE public.features_table SET features_active = false WHERE features_checker IN ('Features.quiz_taking', 'Features.top_up');
SELECT public._credit_turn();
COMMIT;
