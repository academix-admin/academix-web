-- Share loop S1 (ACADEMIX_PLAN Part VIII §10.5): keep guests out of everything but the share loop.
--
-- Guests are Supabase anonymous sign-ins. Their token has role `authenticated` (the same as a real
-- account) plus `is_anonymous: true`. Without this migration, turning anonymous sign-ins on would give
-- every guest every function and policy granted to `authenticated`: wallets, PIN functions, profile
-- creation, quiz pools. Three layers, so one missed spot is not a hole:
--
--   1. PostgREST: a new pre-request function runs first. A guest may call only /rpc/share_* and
--      /rpc/practice_*; anything else answers 403 AX_GUEST_NOT_ALLOWED. Guests skip the idle lock
--      (they have no PIN). Real accounts go on to the existing public.enforce_session(), unchanged.
--   2. Tables: a RESTRICTIVE "no guests" policy on every RLS table in public and personal, and on
--      storage.objects. Restrictive policies are ANDed with the rest, so this also closes Realtime
--      postgres_changes and Storage, which do not pass through PostgREST's pre-request.
--   3. Lambdas: supabase_flutter_authorizer refuses guest tokens (code change, deployed separately).
--
-- Share and practice functions are SECURITY DEFINER and check public.is_guest() themselves where a
-- guest must not act (making a quiz, posting a comment).
--
-- Anonymous sign-ins stay OFF until this migration and the authorizer are both live.
-- Rollback: _share_01_guest_guard.rollback.sql.

-- ---------------------------------------------------------------- CHECK (read only)
-- Expect: pgrst.db_pre_request=public.enforce_session in authenticator's config.
SELECT rolconfig FROM pg_roles WHERE rolname = 'authenticator';
-- Tables that will get the policy, and whether any already has it.
SELECT n.nspname, c.relname,
       EXISTS (SELECT 1 FROM pg_policies p WHERE p.schemaname = n.nspname AND p.tablename = c.relname AND p.policyname = 'ax_no_guests') AS has_policy
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE c.relkind IN ('r', 'p') AND c.relrowsecurity AND n.nspname IN ('public', 'personal')
 ORDER BY 1, 2;
-- Tables published to Realtime (each must be in the list above or have RLS off for a reason).
SELECT schemaname, tablename FROM pg_publication_tables WHERE pubname = 'supabase_realtime';

-- ---------------------------------------------------------------- APPLY
BEGIN;

-- The pre-request hook must still be the one this migration wraps.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_roles
     WHERE rolname = 'authenticator'
       AND 'pgrst.db_pre_request=public.enforce_session' = ANY (rolconfig)
  ) THEN
    RAISE EXCEPTION 'authenticator pgrst.db_pre_request is not public.enforce_session; stop and look';
  END IF;
END $$;

-- True for a guest (anonymous sign-in) request, from the verified token's claims.
CREATE OR REPLACE FUNCTION public.is_guest()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path = ''
AS $function$
  SELECT coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false);
$function$;
REVOKE ALL ON FUNCTION public.is_guest() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_guest() TO anon, authenticated, service_role;

-- What a guest may call through PostgREST.
CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path = ''
AS $function$
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$';
$function$;
REVOKE ALL ON FUNCTION public.guest_allowed_path(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.guest_allowed_path(text) TO anon, authenticated, service_role;

-- 1. The new pre-request: guests first, then the existing gate for everyone else.
CREATE OR REPLACE FUNCTION public.enforce_request()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
AS $function$
BEGIN
  IF public.is_guest() THEN
    IF NOT public.guest_allowed_path(current_setting('request.path', true)) THEN
      RAISE sqlstate 'PGRST' USING
        message = json_build_object('code', 'AX_GUEST_NOT_ALLOWED', 'message', 'Sign up to do this')::text,
        detail = json_build_object('status', 403, 'headers', json_build_object())::text;
    END IF;
    RETURN; -- guests have no PIN, so no idle lock
  END IF;
  PERFORM public.enforce_session();
END;
$function$;
REVOKE ALL ON FUNCTION public.enforce_request() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.enforce_request() TO anon, authenticated, service_role;

ALTER ROLE authenticator SET pgrst.db_pre_request = 'public.enforce_request';

-- 2. No guests on any existing RLS table (public, personal) or in Storage.
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT n.nspname AS s, c.relname AS t
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind IN ('r', 'p') AND c.relrowsecurity AND n.nspname IN ('public', 'personal')
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS ax_no_guests ON %I.%I', r.s, r.t);
    EXECUTE format(
      'CREATE POLICY ax_no_guests ON %I.%I AS RESTRICTIVE FOR ALL TO authenticated '
      'USING (NOT (SELECT public.is_guest())) WITH CHECK (NOT (SELECT public.is_guest()))',
      r.s, r.t);
  END LOOP;
END $$;

DROP POLICY IF EXISTS ax_no_guests ON storage.objects;
CREATE POLICY ax_no_guests ON storage.objects AS RESTRICTIVE FOR ALL TO authenticated
  USING (NOT (SELECT public.is_guest())) WITH CHECK (NOT (SELECT public.is_guest()));

COMMIT;

NOTIFY pgrst, 'reload config';

-- ---------------------------------------------------------------- VERIFY (read only, after apply)
SELECT rolconfig FROM pg_roles WHERE rolname = 'authenticator';
SELECT count(*) AS tables_without_policy
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE c.relkind IN ('r', 'p') AND c.relrowsecurity AND n.nspname IN ('public', 'personal')
   AND NOT EXISTS (SELECT 1 FROM pg_policies p WHERE p.schemaname = n.nspname AND p.tablename = c.relname AND p.policyname = 'ax_no_guests');
-- Then, signed in as the test account: home loads as before (real accounts are unchanged).
