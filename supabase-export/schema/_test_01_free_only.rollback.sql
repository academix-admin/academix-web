-- Opens games with an entry and adding money again, country by country as before (Rwanda stays off: _rwanda_01).
BEGIN;
UPDATE public.features_table SET features_active = true WHERE features_checker IN ('Features.quiz_taking', 'Features.top_up', 'Features.buy_in');
SELECT public._credit_turn();
COMMIT;
