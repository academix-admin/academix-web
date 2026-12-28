-- Push the older website first: this one's Devices page asks my_devices.
BEGIN;
DROP FUNCTION IF EXISTS public.my_devices(jsonb, integer);
DROP FUNCTION IF EXISTS public.end_unused_devices();
COMMIT;
