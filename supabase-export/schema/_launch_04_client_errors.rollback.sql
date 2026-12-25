BEGIN;
SELECT cron.unschedule('client-error-cleanup');
DROP FUNCTION IF EXISTS public.report_client_error(text, text, text, text, text, text);
DROP TABLE IF EXISTS public.client_error_table;
COMMIT;
