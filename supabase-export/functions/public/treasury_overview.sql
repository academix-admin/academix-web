-- schema:   public
-- function: treasury_overview(p_days integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.treasury_overview(p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Treasury.ok',
    'pots', coalesce((SELECT jsonb_agg(jsonb_build_object('pot', pot, 'balance', balance, 'funded', funded_total, 'given', given_total) ORDER BY pot) FROM credit_pot_table), '[]'::jsonb),
    'split', (SELECT config_value::jsonb FROM platform_config_table WHERE config_key = 'credit_pot_split'),
    'income_map', (SELECT config_value::jsonb FROM platform_config_table WHERE config_key = 'income_map'),
    'envelopes', coalesce((SELECT jsonb_agg(jsonb_build_object('envelope', envelope, 'balance', balance, 'received', received_total, 'spent', spent_total) ORDER BY envelope) FROM income_envelope_table), '[]'::jsonb),
    'income_recent', coalesce((SELECT jsonb_agg(z) FROM (SELECT created_at, kind, envelope, amount, source, note FROM income_ledger_table ORDER BY created_at DESC LIMIT 50) z), '[]'::jsonb),
    'advert_cut', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'credit_advert_cut'),
    'balances', coalesce((SELECT to_jsonb(t) - 'currency' - 'waiting' FROM credit_treasury_table t WHERE currency = 'ADC'), '{}'::jsonb),
    'flows', coalesce((SELECT jsonb_agg(x) FROM (SELECT kind, coalesce(pot, '') AS pot, coalesce(source, '') AS source, sum(amount) AS amount, count(*) AS entries
                         FROM credit_treasury_ledger_table WHERE created_at > now() - make_interval(days => LEAST(GREATEST(coalesce(p_days, 30), 1), 365))
                         GROUP BY 1, 2, 3 ORDER BY 1, 4 DESC) x), '[]'::jsonb),
    'recent', coalesce((SELECT jsonb_agg(y) FROM (SELECT created_at, kind, pot, source, amount, note
                          FROM credit_treasury_ledger_table ORDER BY created_at DESC LIMIT 50) y), '[]'::jsonb));
END $function$;
