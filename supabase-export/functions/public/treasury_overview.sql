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
    'today', public.credit_budget_today(),
    'balances', coalesce((SELECT to_jsonb(t) - 'currency' - 'waiting' FROM credit_treasury_table t WHERE currency = 'ADC'), '{}'::jsonb),
    'locked', jsonb_build_object('total', coalesce((SELECT sum(locked) FROM credit_lock_table), 0),
                                 'players', (SELECT count(*) FROM credit_lock_table WHERE locked > 0)),
    'flows', coalesce((SELECT jsonb_agg(x) FROM (SELECT kind, coalesce(source, '') AS source, sum(amount) AS amount, count(*) AS entries
                         FROM credit_treasury_ledger_table WHERE created_at > now() - make_interval(days => LEAST(GREATEST(coalesce(p_days, 30), 1), 365))
                         GROUP BY 1, 2 ORDER BY 1, 3 DESC) x), '[]'::jsonb),
    'recent', coalesce((SELECT jsonb_agg(y) FROM (SELECT created_at, kind, source, amount, note
                          FROM credit_treasury_ledger_table ORDER BY created_at DESC LIMIT 50) y), '[]'::jsonb));
END $function$;
