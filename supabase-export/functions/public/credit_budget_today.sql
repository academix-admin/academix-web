-- schema:   public
-- function: credit_budget_today()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.credit_budget_today()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_start timestamptz := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos';
        v_share numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_budget_share')::numeric, 0.30);
        v_floor numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_daily_floor')::numeric, 0);
        v_income numeric; v_owner numeric; v_given numeric; v_budget numeric;
BEGIN
  SELECT coalesce(sum(amount), 0) INTO v_income FROM credit_treasury_ledger_table
   WHERE kind = 'fund' AND source IN ('fees', 'advert', 'sponsor') AND created_at >= v_start - interval '1 day' AND created_at < v_start;
  SELECT coalesce(sum(amount), 0) INTO v_owner FROM credit_treasury_ledger_table
   WHERE kind = 'fund' AND source = 'owner' AND created_at >= v_start;
  SELECT coalesce(sum(amount), 0) INTO v_given FROM credit_treasury_ledger_table
   WHERE kind = 'mint' AND coalesce(source, '') <> 'GROUP' AND created_at >= v_start;
  v_budget := round(GREATEST(v_floor, v_share * v_income) + v_owner, 2);
  RETURN jsonb_build_object('budget', v_budget, 'given', v_given, 'left', GREATEST(v_budget - v_given, 0),
                            'income_yesterday', v_income, 'owner_today', v_owner, 'share', v_share, 'floor', v_floor);
END $function$;
