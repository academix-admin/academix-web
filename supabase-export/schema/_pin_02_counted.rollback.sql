BEGIN;
DROP FUNCTION IF EXISTS public.pin_take_try(uuid), public.pin_try_right(uuid);
NOTIFY pgrst, 'reload schema';
COMMIT;
