-- D14 step 3 (ACADEMIX_PLAN Part VIII §5, "Expand, Migrate, Contract"): nobody outside the server may
-- ask whether an email or phone has an Academix account any more.
--
-- Before applying, all three must be true:
--   1. create_supabase_users v1 is live (it answers an existing address like a new one): done 19 Dec.
--   2. No client calls these functions: web 4ffefb7 and app a663770 stopped. The web that is LIVE must
--      be a build from 4ffefb7 or later, or its step 1 and step 3 fail with "permission denied".
--   3. Nothing in the database calls them (checked 19 Dec against supabase-export: only their own
--      definitions).
--
-- check_username_exist stays public: usernames are public handles. Rollback:
-- _d14_revoke_identity_checks.rollback.sql.

BEGIN;

REVOKE EXECUTE ON FUNCTION public.check_email_exist(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.check_phone_exist(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_email_exist(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.check_phone_exist(text) TO service_role;

COMMIT;

-- Check: anon and authenticated must show false, service_role true.
SELECT r.rolname,
       has_function_privilege(r.rolname, 'public.check_email_exist(text)', 'EXECUTE') AS email_check,
       has_function_privilege(r.rolname, 'public.check_phone_exist(text)', 'EXECUTE') AS phone_check
  FROM pg_roles r
 WHERE r.rolname IN ('anon', 'authenticated', 'service_role');
