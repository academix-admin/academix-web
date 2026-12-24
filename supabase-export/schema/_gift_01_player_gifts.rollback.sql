BEGIN;
DO $r$ BEGIN IF EXISTS (SELECT 1 FROM public.gift_code_table WHERE status = 'live') THEN RAISE EXCEPTION 'live gifts hold sponsors'' coins; end them first'; END IF; END $r$;
SELECT cron.unschedule('gift-expire') WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'gift-expire');
DROP FUNCTION IF EXISTS public.gift_create(jsonb); DROP FUNCTION IF EXISTS public.gift_claim(text); DROP FUNCTION IF EXISTS public.gift_end(uuid);
DROP FUNCTION IF EXISTS public.gift_mine(); DROP FUNCTION IF EXISTS public._gift_expire(); DROP FUNCTION IF EXISTS public._gift_close(uuid);
DROP TABLE IF EXISTS public.gift_claim_table; DROP TABLE IF EXISTS public.gift_code_table;
DELETE FROM public.platform_config_table WHERE config_key IN ('gift_min_unit', 'gift_max_claims');
COMMIT;
