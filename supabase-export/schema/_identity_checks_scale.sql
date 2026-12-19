-- ── Identity checks that scale (prepared 2026-12-18; APPLIED 2026-12-19 at the owner's request) ─────────────────────────────────
-- Applied one statement at a time through the Management API; verified live: grants unchanged, answers
-- right (an existing username matches in any case and with or without its @), index scans on email and
-- lower(username). Rollback: _identity_checks_scale.rollback.sql.
--
-- Sign-up asks "is this email / phone / username free?" as people type (check_email_exist,
-- check_phone_exist, check_username_exist), and login looks accounts up by email or phone. From the
-- exported schema (a mirror; step 0 confirms it live):
--
--   * users_username has a UNIQUE b-tree index: a lookup is O(log n), a few page reads even at a
--     billion rows. Fine.
--   * users_email and users_phone have NO index: every email/phone check and every login by email
--     or phone reads the whole users_table (O(n)). This is what breaks first as users grow.
--   * idx_users_table_id duplicates the primary key's own index (an extra write on every insert).
--   * The three check functions end in `EXCEPTION WHEN OTHERS THEN RETURN FALSE`: any error (a
--     timeout, a lock) answers "free". Sign-up then fails late, at account creation. Errors must
--     surface so the app and web can say "couldn't check, try again" (both already handle that).
--   * Usernames are unique only case-sensitively; the apps send lowercase, but the server doesn't
--     enforce it, so '@Ada' and '@ada' could both exist through the API.
--
-- Run in the Supabase SQL editor, ONE statement at a time (CREATE INDEX CONCURRENTLY cannot run inside
-- a transaction block). Each index build takes no table lock that blocks sign-ups or logins.
-- The bloom/cuckoo filter in front of these checks (ACADEMIX_PLAN Part VIII, "Scale") comes later and
-- needs these indexes underneath it anyway: a filter can say "definitely free", never "taken".

-- 0. Confirm the live state first (read-only).
SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'users_table';
-- Any usernames that differ only by case? Must return 0 rows before step 3.
SELECT lower(users_username) AS name, count(*) FROM public.users_table
 GROUP BY lower(users_username) HAVING count(*) > 1;

-- 1. Email and phone lookups become O(log n).
CREATE INDEX CONCURRENTLY IF NOT EXISTS users_table_users_email_idx ON public.users_table (users_email);
CREATE INDEX CONCURRENTLY IF NOT EXISTS users_table_users_phone_idx ON public.users_table (users_phone);

-- 2. The duplicate of the primary key's index (only if step 0 shows users_table_pkey exists).
DROP INDEX CONCURRENTLY IF EXISTS public.idx_users_table_id;

-- 3. One username per spelling, whatever the case (only if step 0's second query returned 0 rows).
CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS users_table_username_lower_key
  ON public.users_table (lower(users_username));

-- 4. The checks: errors surface (no "free" on failure); username compares case-insensitively and
--    uses the index from step 3.
CREATE OR REPLACE FUNCTION public.check_username_exist(p_username text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.users_table
     WHERE lower(users_username) = lower(CASE WHEN left(p_username, 1) = '@' THEN p_username ELSE '@' || p_username END)
  );
$function$;

CREATE OR REPLACE FUNCTION public.check_email_exist(p_email text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.users_table
     WHERE users_email = p_email AND users_login_type = 'UserLoginType.email'
  );
$function$;

CREATE OR REPLACE FUNCTION public.check_phone_exist(p_phone text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.users_table
     WHERE users_phone = p_phone AND users_login_type = 'UserLoginType.phone'
  );
$function$;

-- 5. Check afterwards (read-only): each should show an Index Scan, not a Seq Scan.
EXPLAIN SELECT public.check_email_exist('someone@example.com');
EXPLAIN SELECT 1 FROM public.users_table WHERE users_email = 'someone@example.com';
EXPLAIN SELECT 1 FROM public.users_table WHERE users_phone = '+2348000000000';
EXPLAIN SELECT 1 FROM public.users_table WHERE lower(users_username) = '@someone';
