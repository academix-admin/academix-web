-- =====================================================================================
-- C2 + C3 lockdown. PREPARED 2026-10-17, NOT APPLIED. Review, test locally (TESTING.md), then
-- you apply it to production.
-- Findings: jimsteps/docs/AUDIT.md §9 C2, C3, both checked live (read-only) on 2026-10-17.
--
-- C2  redirect_consume_table and redirect_link_table are readable by anon: a permissive
--     SELECT ... USING (true) policy plus the default table grants. A consume id is the credential
--     /api/consume-redirect turns into a session.
-- C3  update_user_payment is SECURITY INVOKER, has no caller check, and EXECUTE is granted to
--     PUBLIC, anon and authenticated. Today only the absence of a permissive UPDATE policy on
--     transaction_table stops a user marking their own top-up as paid.
--
-- CALL SITES (searched 2026-10-17: academix-web/src, every aws-export Lambda, academix-app/lib,
-- academix-manangement/src, every function in supabase-export):
--   create_redirect_consumer  academix-app, as the signed-in user  -> SECURITY DEFINER; authenticated
--   fetch_redirect_links      academix-app, signed in or not        -> SECURITY DEFINER; anon + authenticated
--   consume_redirect          academix-web /api/consume-redirect, service role -> service_role only
--   update_user_payment       Lambdas make_payment, process_fluttewave_to_supabase_hook_message,
--                             refresh_transaction, transaction_scheduler_worker, all service role
--                                                                    -> service_role only + internal guard
--   No other SQL function touches the two redirect tables, and no INVOKER function calls any of the
--   four functions changed here, so no revoke strands a caller (the Q37 trap).
--
-- WHY SECURITY DEFINER IS SAFE FOR THE TWO REDIRECT FUNCTIONS: both already take identity from
-- auth.uid() and accept no user id. DEFINER only changes whose privileges reach the tables, which
-- is what lets every client grant on those tables be removed.
--
-- One transaction. The pre-assertions refuse to run on a database this file wasn't written for;
-- the post-assertions roll everything back if the result isn't exactly what is intended.
-- Rollback: 03_rollback.sql (it re-opens C2 and C3 by design).
-- =====================================================================================

BEGIN;

-- ---- 1. Pre-assertions --------------------------------------------------------------
DO $pre$
DECLARE
  r record;
  n integer;
BEGIN
  SELECT count(*) INTO n
  FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
  WHERE ns.nspname = 'public'
    AND p.proname IN ('create_redirect_consumer', 'fetch_redirect_links', 'consume_redirect', 'update_user_payment');
  IF n <> 4 THEN
    RAISE EXCEPTION 'precheck: expected exactly 4 functions (one overload each), found %', n;
  END IF;

  FOR r IN
    SELECT p.proname, p.prosecdef
    FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
    WHERE ns.nspname = 'public'
      AND p.proname IN ('create_redirect_consumer', 'fetch_redirect_links', 'consume_redirect', 'update_user_payment')
  LOOP
    IF r.prosecdef THEN
      RAISE EXCEPTION 'precheck: % is already SECURITY DEFINER; this file was written for INVOKER', r.proname;
    END IF;
  END LOOP;

  -- The update_user_payment body must be the reviewed one (supabase-export mirror, LF-normalised).
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.update_user_payment(text,numeric,text,text,text,text,text,numeric)'::regprocedure) <> '6542831f49169fa5270f6f9eb0a7c450' THEN
    RAISE EXCEPTION 'precheck: live update_user_payment body differs from the reviewed mirror; re-export and re-review';
  END IF;

  -- The DEFINER functions must not be subject to RLS on the tables they use: their owner must own
  -- the tables (or bypass RLS), and RLS must not be FORCEd.
  FOR r IN
    SELECT c.relname, c.relowner, c.relforcerowsecurity
    FROM pg_class c JOIN pg_namespace ns ON ns.oid = c.relnamespace
    WHERE ns.nspname = 'public' AND c.relname IN ('redirect_consume_table', 'redirect_link_table')
  LOOP
    IF r.relforcerowsecurity THEN
      RAISE EXCEPTION 'precheck: % has FORCE ROW LEVEL SECURITY; DEFINER functions would be blocked', r.relname;
    END IF;
    IF EXISTS (
      SELECT 1 FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
      JOIN pg_roles o ON o.oid = p.proowner
      WHERE ns.nspname = 'public'
        AND p.proname IN ('create_redirect_consumer', 'fetch_redirect_links')
        AND p.proowner <> r.relowner AND NOT o.rolbypassrls
    ) THEN
      RAISE EXCEPTION 'precheck: a redirect function owner neither owns % nor bypasses RLS', r.relname;
    END IF;
  END LOOP;
END
$pre$;

-- ---- 2. C2: the redirect tables ------------------------------------------------------
-- RLS stays ON with no permissive policy, so only the table owner and service_role (BYPASSRLS)
-- reach the rows. The restrictive ax_rpc_only_* policies are left alone; they only ever subtract.
DROP POLICY IF EXISTS "Enable read access for all users"            ON public.redirect_consume_table;
DROP POLICY IF EXISTS "Enable insert for authenticated users only"  ON public.redirect_consume_table;
DROP POLICY IF EXISTS "Enable read access for all users"            ON public.redirect_link_table;

REVOKE ALL ON TABLE public.redirect_consume_table FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.redirect_link_table    FROM PUBLIC, anon, authenticated;

ALTER FUNCTION public.create_redirect_consumer(text, text) SECURITY DEFINER;
ALTER FUNCTION public.create_redirect_consumer(text, text) SET search_path = public, extensions, personal, pg_temp;
REVOKE ALL     ON FUNCTION public.create_redirect_consumer(text, text) FROM PUBLIC, anon;
GRANT  EXECUTE ON FUNCTION public.create_redirect_consumer(text, text) TO authenticated, service_role;

ALTER FUNCTION public.fetch_redirect_links(text[]) SECURITY DEFINER;
ALTER FUNCTION public.fetch_redirect_links(text[]) SET search_path = public, extensions, personal, pg_temp;
REVOKE ALL     ON FUNCTION public.fetch_redirect_links(text[]) FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION public.fetch_redirect_links(text[]) TO anon, authenticated, service_role;

REVOKE ALL     ON FUNCTION public.consume_redirect(uuid) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.consume_redirect(uuid) TO service_role;

-- ---- 3. C3: update_user_payment ------------------------------------------------------
-- Body = the reviewed body, unchanged, nested inside a service-role guard (generated from the
-- mirror by gen_c2c3.py; see the precheck md5 above). SECURITY INVOKER is kept.
CREATE OR REPLACE FUNCTION public.update_user_payment(event text, amount numeric, currency text, status text, reference text, id text DEFAULT NULL::text, service text DEFAULT NULL::text, fw_fee numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path = public, extensions, personal
AS $function$
DECLARE
    verify_amount       BOOLEAN := FALSE;
    type                TEXT;
    old_id              UUID;
    sender_amount       NUMERIC;
    sender_fee          NUMERIC;
    receiver_amount     NUMERIC;
    expected_amount     NUMERIC;
    sender_status       TEXT;
    receiver_status     TEXT;
    new_sender_status   TEXT;
    new_receiver_status TEXT;
    is_fiat_transaction BOOLEAN;
BEGIN
    -- [C3 guard, 2026-10] Service role only. Deliberately OUTSIDE the inner EXCEPTION block,
    -- which turns every error into RETURN NULL: an unauthorised call must fail loudly, and
    -- must stay refused even if this function is later made SECURITY DEFINER (Q35).
    -- Allowed: a request carrying a service_role JWT (the four Lambdas, via PostgREST), or a direct
    -- database session with NO JWT claims at all as an admin role (SQL editor, migrations).
    -- PostgREST sets request.jwt.claims on every request, anon included, so a client never
    -- matches the second branch. (Stricter than the handle_user_payment pattern, which trusts
    -- session_user alone, so it can't be exercised by a test that switches role.)
    IF NOT (coalesce(auth.jwt()->>'role', '') = 'service_role'
            OR (coalesce(current_setting('request.jwt.claims', true), '') = ''
                AND session_user IN ('postgres', 'supabase_admin'))) THEN
        RAISE EXCEPTION 'not_authorized: update_user_payment is service-role only'
              USING errcode = '42501';
    END IF;

    BEGIN
        IF amount IS NULL OR amount <= 0
           OR event IS NULL OR currency IS NULL
           OR status IS NULL OR reference IS NULL
           OR (id IS NULL AND (status <> 'FAILED' AND status <> 'RETRY'))
        THEN
            RETURN NULL;
        END IF;

        -- ── Resolve the row by reference ─────────────────────────────────────────
        IF substring(reference, 1, 3) = 'ADC' THEN
            SELECT transaction_id, transaction_type,
                   transaction_sender_amount, transaction_fee, transaction_receiver_amount,
                   transaction_sender_status, transaction_receiver_status
            INTO   old_id, type,
                   sender_amount, sender_fee, receiver_amount,
                   sender_status, receiver_status
            FROM   transaction_table
            WHERE  transaction_sender_reference = reference
            FOR UPDATE;

        ELSIF substring(reference, 1, 3) = 'REF' THEN
            SELECT transaction_id, transaction_type,
                   transaction_sender_amount, transaction_receiver_amount,
                   transaction_sender_status, transaction_receiver_status
            INTO   old_id, type,
                   sender_amount, receiver_amount,
                   sender_status, receiver_status
            FROM   transaction_table
            WHERE  transaction_receiver_reference = reference
            FOR UPDATE;

        ELSE
            RETURN NULL;
        END IF;

        IF old_id IS NULL OR type IS NULL THEN RETURN NULL; END IF;

        -- ── RETRY: stamp flag and return — skip amount verification entirely ──────
        -- The row must still be pending on both sides; if it's already been
        -- resolved (success or failed) a retry stamp makes no sense.
        IF status = 'RETRY' THEN
            IF sender_status <> 'TransactionStatus.pending'
               OR receiver_status <> 'TransactionStatus.pending'
            THEN
                RETURN NULL;
            END IF;

            UPDATE transaction_table
               SET transaction_retry_status = TRUE,
                   transaction_updated_at   = now()
             WHERE transaction_id = old_id;

            RETURN jsonb_build_object(
                'transaction_id',              old_id,
                'transaction_receiver_status', receiver_status,
                'transaction_sender_status',   sender_status
            );
        END IF;

        -- ── Amount verification (FAILED and SUCCESSFUL paths) ────────────────────
        IF type = 'TransactionType.top_up' THEN
            expected_amount := sender_amount + sender_fee;
        ELSIF type = 'TransactionType.withdraw' THEN
            expected_amount := receiver_amount;
        ELSIF type = 'TransactionType.buy_in' THEN
            expected_amount := sender_amount + sender_fee;
        ELSE
            -- quiz / participation / unknown — no external payment amount to verify
            expected_amount := amount;
        END IF;

        verify_amount := (amount BETWEEN (expected_amount - 1) AND expected_amount)
            AND sender_status   = 'TransactionStatus.pending'
            AND receiver_status = 'TransactionStatus.pending';

        IF NOT verify_amount THEN RETURN NULL; END IF;

        -- ── Resolve new statuses ─────────────────────────────────────────────────
        IF status = 'SUCCESSFUL' THEN
            new_sender_status   := 'TransactionStatus.success';
            new_receiver_status := 'TransactionStatus.success';
        ELSIF status = 'FAILED' THEN
            new_sender_status   := 'TransactionStatus.failed';
            new_receiver_status := 'TransactionStatus.failed';
        ELSE
            RETURN NULL;
        END IF;

        is_fiat_transaction := type IN (
            'TransactionType.top_up',
            'TransactionType.withdraw',
            'TransactionType.buy_in'
        );

        UPDATE transaction_table
           SET transaction_receiver_status = new_receiver_status,
               transaction_sender_status   = new_sender_status,
               transaction_external_id     = id,
               transaction_service         = service,
               transaction_updated_at      = now(),
               transaction_retry_status    = FALSE,
               transaction_external_fee    = COALESCE(fw_fee, transaction_external_fee),
               transaction_ledger_status   = CASE
                   WHEN status = 'SUCCESSFUL' AND is_fiat_transaction THEN 'pending'
                   ELSE NULL
               END
         WHERE transaction_id = old_id;

        RETURN jsonb_build_object(
            'transaction_id',              old_id,
            'transaction_receiver_status', new_receiver_status,
            'transaction_sender_status',   new_sender_status
        );

    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE 'Payment Update Error: %', SQLERRM;
            RETURN NULL;
    END;
END;
$function$;

REVOKE ALL     ON FUNCTION public.update_user_payment(text,numeric,text,text,text,text,text,numeric) FROM PUBLIC, anon, authenticated;
GRANT  EXECUTE ON FUNCTION public.update_user_payment(text,numeric,text,text,text,text,text,numeric) TO service_role;

-- ---- 4. Post-assertions: anything other than the intended state rolls everything back ----
DO $post$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['public.redirect_consume_table', 'public.redirect_link_table'] LOOP
    IF has_table_privilege('anon', t, 'SELECT') OR has_table_privilege('authenticated', t, 'SELECT')
       OR has_table_privilege('anon', t, 'INSERT') OR has_table_privilege('authenticated', t, 'INSERT')
       OR has_table_privilege('anon', t, 'UPDATE') OR has_table_privilege('authenticated', t, 'UPDATE')
       OR has_table_privilege('anon', t, 'DELETE') OR has_table_privilege('authenticated', t, 'DELETE') THEN
      RAISE EXCEPTION 'postcheck: a client role still has privileges on %', t;
    END IF;
  END LOOP;

  IF EXISTS (SELECT 1 FROM pg_policies
             WHERE tablename IN ('redirect_consume_table', 'redirect_link_table')
               AND permissive = 'PERMISSIVE') THEN
    RAISE EXCEPTION 'postcheck: a permissive policy remains on a redirect table';
  END IF;

  IF has_function_privilege('anon', 'public.update_user_payment(text,numeric,text,text,text,text,text,numeric)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.update_user_payment(text,numeric,text,text,text,text,text,numeric)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.update_user_payment(text,numeric,text,text,text,text,text,numeric)', 'EXECUTE') THEN
    RAISE EXCEPTION 'postcheck: update_user_payment grants are wrong';
  END IF;
  IF position('service-role only' IN (SELECT prosrc FROM pg_proc WHERE oid = 'public.update_user_payment(text,numeric,text,text,text,text,text,numeric)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION 'postcheck: update_user_payment guard missing';
  END IF;

  IF has_function_privilege('anon', 'public.consume_redirect(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.consume_redirect(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.consume_redirect(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'postcheck: consume_redirect grants are wrong';
  END IF;

  IF has_function_privilege('anon', 'public.create_redirect_consumer(text,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.create_redirect_consumer(text,text)', 'EXECUTE')
     OR NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.create_redirect_consumer(text,text)'::regprocedure) THEN
    RAISE EXCEPTION 'postcheck: create_redirect_consumer is wrong';
  END IF;

  IF NOT has_function_privilege('anon', 'public.fetch_redirect_links(text[])', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.fetch_redirect_links(text[])', 'EXECUTE')
     OR NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.fetch_redirect_links(text[])'::regprocedure) THEN
    RAISE EXCEPTION 'postcheck: fetch_redirect_links is wrong';
  END IF;
END
$post$;

COMMIT;
