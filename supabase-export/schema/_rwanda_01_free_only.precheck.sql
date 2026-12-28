-- One row. known: the two rows are there and on for Nigeria and Rwanda in every language. holding: people registered in Rwanda with money, who could not withdraw it.
SELECT count(*) = 2 AND bool_and((SELECT bool_and((l.value -> 'rw' ->> 'value')::boolean AND (l.value -> 'ng' ->> 'value')::boolean) FROM jsonb_each(country_control) l)) AS known,
  (SELECT count(*) FROM public.users_table u JOIN public.country_table c USING (country_id) WHERE lower(c.country_two_iso_code) = 'rw') AS people,
  (SELECT count(*) FROM public.users_table u JOIN public.country_table c USING (country_id) JOIN personal.users_balance_table b USING (users_id)
    WHERE lower(c.country_two_iso_code) = 'rw' AND b.users_balance_amount > 0) AS holding
  FROM public.features_table WHERE features_checker IN ('Features.quiz_taking', 'Features.top_up');
