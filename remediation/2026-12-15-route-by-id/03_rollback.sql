-- =====================================================================================
-- Rollback for 02_migration.sql (route by id). Drops the three functions; nothing else changed.
-- Clients that call them get "function does not exist" and fall back to the list the record came
-- from (the app's RouteRecord onMissing), so this is safe to run at any time.
-- =====================================================================================

BEGIN;

DO $pre$
BEGIN
  IF to_regprocedure('public.get_category_by_id(text,uuid)') IS NULL
     AND to_regprocedure('public.get_topic_by_id(text,uuid)') IS NULL
     AND to_regprocedure('public.get_quiz_topic_by_id(text,uuid)') IS NULL THEN
    RAISE EXCEPTION 'route-by-id rollback: nothing to roll back';
  END IF;
END
$pre$;

DROP FUNCTION IF EXISTS public.get_category_by_id(text, uuid);
DROP FUNCTION IF EXISTS public.get_topic_by_id(text, uuid);
DROP FUNCTION IF EXISTS public.get_quiz_topic_by_id(text, uuid);

COMMIT;
