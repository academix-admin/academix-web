-- Rollback for _share_01_guest_guard.sql. Turn anonymous sign-ins OFF first.
BEGIN;

ALTER ROLE authenticator SET pgrst.db_pre_request = 'public.enforce_session';

DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT schemaname AS s, tablename AS t FROM pg_policies WHERE policyname = 'ax_no_guests'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS ax_no_guests ON %I.%I', r.s, r.t);
  END LOOP;
END $$;

DROP FUNCTION IF EXISTS public.enforce_request();
DROP FUNCTION IF EXISTS public.guest_allowed_path(text);
DROP FUNCTION IF EXISTS public.is_guest();

COMMIT;

NOTIFY pgrst, 'reload config';
