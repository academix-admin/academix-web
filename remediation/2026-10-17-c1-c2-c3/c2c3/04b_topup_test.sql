-- =====================================================================================
-- Top-up through the REAL balance trigger, after 02_migration.sql. Needs the full academix schema
-- (the local stack restored from the dump; see TESTING.md), run as a superuser (supabase_admin).
-- Proves the four payment Lambdas' service-role call still credits a balance. Rolled back at the end.
-- =====================================================================================
BEGIN;

CREATE TEMP TABLE _results (n serial, outcome text, label text);

CREATE FUNCTION pg_temp.check_as(p_role text, p_claims jsonb, p_sql text, p_expect text, p_label text)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_result text; v_outcome text;
BEGIN
  PERFORM set_config('request.jwt.claims', p_claims::text, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(p_claims->>'sub', ''), true);
  PERFORM set_config('request.jwt.claim.role', coalesce(p_claims->>'role', ''), true);
  -- PostgREST reports '/rpc/<fn>' for a function call and '/<table>' for direct table access.
  PERFORM set_config('request.path', CASE WHEN p_sql ~* '^[[:space:]]*select[[:space:]]+public[.][a-z_]+[(]' THEN '/rpc/call' ELSE '/table' END, true);
  EXECUTE format('SET LOCAL ROLE %I', p_role);
  BEGIN EXECUTE p_sql INTO v_result; v_outcome := 'allowed';
  EXCEPTION WHEN insufficient_privilege THEN v_outcome := 'denied'; END;
  RESET ROLE;
  INSERT INTO _results (outcome, label) VALUES (CASE WHEN v_outcome = p_expect THEN 'PASS' ELSE 'FAIL' END,
    p_label || ' [expected ' || p_expect || ', got ' || v_outcome || ']');
  RETURN v_result;
END $f$;

SET LOCAL session_replication_role = replica;
INSERT INTO public.users_table (users_id, users_username, users_names, users_email, users_dob, users_sex,
                                roles_id, country_id, language_id, users_phone, users_login_type)
VALUES ('00000000-0000-4000-8000-0000000000a1', 'c2c3_test_user', 'C2C3 Test', 'c2c3@test.invalid',
        '1990-01-01', 'x', gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), '+000', 'UserLoginType.email')
ON CONFLICT DO NOTHING;
SET LOCAL session_replication_role = origin;

-- ---- B. The service-role path still credits a top-up (full schema only) -------------
SET LOCAL session_replication_role = replica;
INSERT INTO public.payment_profile_table (payment_profile_id, users_id, payment_method_id)
VALUES ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000a1', gen_random_uuid())
ON CONFLICT DO NOTHING;
INSERT INTO personal.users_balance_table (users_id, users_balance_amount)
VALUES ('00000000-0000-4000-8000-0000000000a1', 0)
ON CONFLICT (users_id) DO UPDATE SET users_balance_amount = 0;
INSERT INTO public.transaction_table (
  transaction_type, transaction_sender_amount, transaction_fee, transaction_receiver_amount,
  transaction_sender_rate, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount,
  payment_profile_sender_id, payment_profile_receiver_id, transaction_sender_reference, transaction_receiver_reference)
VALUES ('TransactionType.top_up', 1000, 20, 1000, 1, 1, 0, 0,
        '00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b1', 'ADC-C2C3-TEST', 'REF-C2C3-TEST');
SET LOCAL session_replication_role = origin;

DO $topup$
DECLARE
  v jsonb;
  v_balance numeric;
BEGIN
  v := pg_temp.check_as('service_role', '{"role":"service_role"}',
    $q$SELECT public.update_user_payment('PaymentEvent.charge', 1020, 'NGN', 'SUCCESSFUL', 'ADC-C2C3-TEST', '1', 'FLUTTERWAVE', 0)::text$q$,
    'allowed', 'B1 service role can call update_user_payment')::jsonb;
  INSERT INTO _results (outcome, label) VALUES
    (CASE WHEN v->>'transaction_sender_status' = 'TransactionStatus.success' THEN 'PASS' ELSE 'FAIL' END,
     'B2 the pending top-up is marked successful [got ' || coalesce(v::text, 'NULL (an error was swallowed: check NOTICEs)') || ']');
  SELECT users_balance_amount INTO v_balance FROM personal.users_balance_table
  WHERE users_id = '00000000-0000-4000-8000-0000000000a1';
  INSERT INTO _results (outcome, label) VALUES
    (CASE WHEN v_balance = 1000 THEN 'PASS' ELSE 'FAIL' END,
     'B3 the balance trigger credited 1000 [balance now ' || coalesce(v_balance::text, 'null') || ']');
END
$topup$;

SELECT outcome, label FROM _results ORDER BY n;
ROLLBACK;
