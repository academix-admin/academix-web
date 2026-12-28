-- One row, the first two true; then the credits that would stop running out at once, by country.
SELECT to_regprocedure('public._open_here(text, uuid, text)') IS NOT NULL AS open_is_live,
  NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('_credit_keeps', '_credit_turn', '_games_open_for')) AS names_free,
  (SELECT jsonb_object_agg(k, n) FROM (SELECT coalesce(c.country_two_iso_code, '?') AS k, count(*) AS n FROM redeem_code_table r JOIN users_table u USING (users_id) LEFT JOIN country_table c USING (country_id) WHERE r.redeem_code_active AND r.redeem_code_expires > now() GROUP BY 1) x) AS running_out_now;
