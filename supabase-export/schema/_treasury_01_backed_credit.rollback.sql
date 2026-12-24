BEGIN;
SELECT cron.unschedule('treasury-expire');
DROP TRIGGER IF EXISTS treasury_on_credit ON public.redeem_code_table;
DROP TRIGGER IF EXISTS treasury_on_seat ON public.redeemable_table;
DROP TRIGGER IF EXISTS treasury_on_settle ON public.pools_table;
DROP FUNCTION IF EXISTS public.treasury_fund(numeric, text, text);
DROP FUNCTION IF EXISTS public.treasury_overview(int);
DROP FUNCTION IF EXISTS public._treasury_expire();
DROP FUNCTION IF EXISTS public._treasury_release_waiting();
DROP FUNCTION IF EXISTS public._treasury_on_settle();
DROP FUNCTION IF EXISTS public._treasury_on_seat();
DROP FUNCTION IF EXISTS public._treasury_on_credit();
DROP FUNCTION IF EXISTS public._treasury_post(text, numeric, text, uuid, uuid, uuid, text);
ALTER TABLE public.redeem_code_table DROP COLUMN IF EXISTS redeem_code_closed_at;
ALTER TABLE public.redeem_code_table DROP COLUMN IF EXISTS redeem_code_backing;
DROP TABLE IF EXISTS public.credit_treasury_ledger_table;
DROP TABLE IF EXISTS public.credit_treasury_table;
DROP FUNCTION IF EXISTS public._treasury_ledger_append_only();
DELETE FROM public.platform_config_table WHERE config_key = 'treasury_fee_share';
CREATE OR REPLACE FUNCTION public.play_credit_summary(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: your play credit for the Payment page: the total, the switch, each live credit (where it
-- came from, what is left, when it expires) and the 30 most recent used or expired ones.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Credit.sign_in');
  END IF;
  RETURN (
    WITH l AS (SELECT * FROM _play_credit_lots(v_user))
    SELECT jsonb_build_object(
      'status', 'Credit.ok',
      'auto_use', COALESCE((SELECT auto_use FROM play_credit_setting_table WHERE users_id = v_user), TRUE),
      'balance', COALESCE((SELECT sum(remaining) FROM l WHERE live), 0),
      'next_expiry', (SELECT min(expires) FROM l WHERE live),
      'credits', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', code_id, 'description', description, 'source', source,
                'amount', amount, 'remaining', remaining, 'expires', expires, 'created_at', created_at) ORDER BY expires NULLS LAST, created_at)
                FROM l WHERE live), '[]'::jsonb),
      'history', COALESCE((SELECT jsonb_agg(x.j ORDER BY x.created_at DESC) FROM (
                SELECT jsonb_build_object('id', code_id, 'description', description, 'source', source, 'amount', amount,
                  'remaining', remaining, 'expires', expires, 'created_at', created_at,
                  'state', CASE WHEN remaining <= 0 THEN 'used' ELSE 'expired' END) AS j, created_at
                FROM l WHERE NOT live ORDER BY created_at DESC LIMIT 30) x), '[]'::jsonb)));
END;
$function$;
COMMIT;
