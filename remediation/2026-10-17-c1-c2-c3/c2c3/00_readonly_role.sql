-- =====================================================================================
-- A dedicated read-only role for live checks, replacing the Management API personal access
-- token (which can do anything to every project in the account). PREPARED, NOT APPLIED.
--
-- What it can do: read the system catalogs: functions, grants, policies, owners, md5 of
-- function bodies, has_table_privilege / has_function_privilege. That covers every live check
-- in this package (01_precheck.sql) and the C2/C3 checks run on 2026-10-17, except the row
-- counts, which are left out on purpose.
-- What it cannot do: read any application table (no table grants), execute application
-- functions, write anything (default_transaction_read_only), or log in through PostgREST.
--
-- Run once in the SQL editor as postgres. The password is generated INSIDE the database and
-- shown once as a NOTICE, so it is never typed into this file or the editor's saved history.
-- Copy it into a file outside every repository (see TESTING.md "Connecting as ax_readonly").
-- =====================================================================================

DO $role$
DECLARE
  v_password text := encode(extensions.gen_random_bytes(24), 'hex');
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ax_readonly') THEN
    RAISE EXCEPTION 'ax_readonly already exists; to rotate its password use ALTER ROLE as below';
  END IF;
  EXECUTE format('CREATE ROLE ax_readonly LOGIN NOINHERIT NOCREATEDB NOCREATEROLE NOREPLICATION '
                 'CONNECTION LIMIT 3 PASSWORD %L', v_password);
  RAISE NOTICE 'ax_readonly password (shown once, store it outside the repo): %', v_password;
END
$role$;

ALTER ROLE ax_readonly SET default_transaction_read_only = on;
ALTER ROLE ax_readonly SET statement_timeout = '30s';
ALTER ROLE ax_readonly SET idle_in_transaction_session_timeout = '60s';

-- The catalog is readable by every role already; nothing else is granted. Make sure no default
-- privilege or PUBLIC grant hands it more than that:
REVOKE ALL ON ALL TABLES    IN SCHEMA public   FROM ax_readonly;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public   FROM ax_readonly;
REVOKE ALL ON ALL TABLES    IN SCHEMA personal FROM ax_readonly;

-- Verify (expect: can_login t, read_only on, and every application-table check false):
SELECT r.rolname, r.rolcanlogin AS can_login, r.rolconfig,
       has_table_privilege('ax_readonly', 'public.transaction_table', 'SELECT')     AS reads_transactions,
       has_table_privilege('ax_readonly', 'public.payment_details_table', 'SELECT') AS reads_payment_details,
       has_table_privilege('ax_readonly', 'personal.users_balance_table', 'SELECT') AS reads_balances
FROM pg_roles r WHERE r.rolname = 'ax_readonly';

-- Rotate the password later:
--   DO $$ DECLARE p text := encode(extensions.gen_random_bytes(24), 'hex'); BEGIN
--     EXECUTE format('ALTER ROLE ax_readonly PASSWORD %L', p); RAISE NOTICE 'new password: %', p; END $$;
-- Remove it:
--   DROP ROLE ax_readonly;
