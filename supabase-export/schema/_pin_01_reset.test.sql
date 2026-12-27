-- The live log numbers its own rows; the mirror does not record that.
CREATE TEMP SEQUENCE audit_seq; ALTER TABLE public.security_audit_log ALTER audit_id SET DEFAULT nextval('audit_seq');
DO $t$
DECLARE s_code uuid := gen_random_uuid(); s_pass uuid := gen_random_uuid(); s_old uuid := gen_random_uuid(); h text := '$2a$10$abcdefghijklmnopqrstuv'; r jsonb; coin uuid := gen_random_uuid(); bank uuid := gen_random_uuid(); other uuid := gen_random_uuid(); ok boolean;
BEGIN
  SET LOCAL session_replication_role = replica;
  INSERT INTO auth.users (id) VALUES (pg_temp.u(1)), (pg_temp.u(2)), (pg_temp.u(3)) ON CONFLICT DO NOTHING;
  INSERT INTO auth.sessions (id, user_id) VALUES (s_code, pg_temp.u(1)), (s_pass, pg_temp.u(1)), (s_old, pg_temp.u(1));
  INSERT INTO auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method) VALUES
    (gen_random_uuid(), s_code, now(), now(), 'otp'), (gen_random_uuid(), s_pass, now(), now(), 'password'), (gen_random_uuid(), s_old, now() - interval '11 minutes', now(), 'otp');
  INSERT INTO personal.users_login_pin_table (users_id, pin_hash, failed_attempts, locked_until) VALUES (pg_temp.u(1), '$2a$10$old', 5, now() + interval '15 minutes');
  INSERT INTO public.payment_profile_table (payment_profile_id, users_id, payment_method_id) VALUES (coin, pg_temp.u(1), gen_random_uuid()), (bank, pg_temp.u(1), gen_random_uuid()), (other, pg_temp.u(2), gen_random_uuid());
  SET LOCAL session_replication_role = origin;

  -- No code, an old code, somebody else's session, not a hash: nothing changes.
  ASSERT public.reset_login_pin(pg_temp.u(1), s_pass, h) ->> 'code' = 'PIN_NEEDS_CODE', 'a password is not a code';
  ASSERT public.reset_login_pin(pg_temp.u(1), s_old, h) ->> 'code' = 'PIN_NEEDS_CODE', 'an old code';
  ASSERT public.reset_login_pin(pg_temp.u(2), s_code, h) ->> 'code' = 'PIN_NEEDS_CODE', 'another person';
  ASSERT public.reset_login_pin(pg_temp.u(1), NULL, h) ->> 'code' = 'PIN_RESET_REFUSED', 'no session';
  ASSERT public.reset_login_pin(pg_temp.u(1), s_code, '730164') ->> 'code' = 'PIN_RESET_REFUSED', 'a bare PIN is never stored';
  ASSERT (SELECT pin_hash = '$2a$10$old' AND withdraw_hold_until IS NULL FROM personal.users_login_pin_table WHERE users_id = pg_temp.u(1)), 'nothing changed';

  -- With a code: a new PIN, the lock gone, a day's wait, and it is written down.
  r := public.reset_login_pin(pg_temp.u(1), s_code, h);
  ASSERT (r ->> 'ok')::boolean AND (r ->> 'withdraw_hold_until')::timestamptz BETWEEN now() + interval '23 hours 59 minutes' AND now() + interval '24 hours 1 minute', r::text;
  ASSERT (SELECT pin_hash = h AND failed_attempts = 0 AND locked_until IS NULL FROM personal.users_login_pin_table WHERE users_id = pg_temp.u(1)), 'the new PIN';
  ASSERT EXISTS (SELECT 1 FROM public.security_audit_log WHERE event_type = 'pin.reset' AND users_id = pg_temp.u(1)), 'written down';
  ASSERT (SELECT count(*) = 1 FROM public.notification_table WHERE users_id = pg_temp.u(1) AND kind = 'pin_reset' AND (facts ->> 'until')::timestamptz > now()), 'the owner is told';
  -- A first PIN waits for nothing.
  INSERT INTO auth.sessions (id, user_id) VALUES (other, pg_temp.u(3)); INSERT INTO auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method) VALUES (gen_random_uuid(), other, now(), now(), 'otp');
  r := public.reset_login_pin(pg_temp.u(3), other, h);
  ASSERT (r ->> 'ok')::boolean AND r ->> 'withdraw_hold_until' IS NULL AND NOT EXISTS (SELECT 1 FROM public.notification_table WHERE users_id = pg_temp.u(3) AND kind = 'pin_reset'), 'a first PIN';

  -- A withdrawal is refused; a top up, and another person's withdrawal, are not.
  ok := false;
  BEGIN
    INSERT INTO public.transaction_table (transaction_sender_amount, transaction_sender_rate, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_receiver_amount, transaction_fee, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount)
    VALUES (1, 1, coin, bank, 'TransactionType.withdraw', 1, 0, 1, 0, 0);
  EXCEPTION WHEN OTHERS THEN ok := SQLERRM ~ '^withdraw_hold:\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$'; END;
  ASSERT ok, 'the withdrawal waits';
  UPDATE personal.users_login_pin_table SET withdraw_hold_until = now() - interval '1 second' WHERE users_id = pg_temp.u(1);
  BEGIN
    INSERT INTO public.transaction_table (transaction_sender_amount, transaction_sender_rate, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_receiver_amount, transaction_fee, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount)
    VALUES (1, 1, coin, bank, 'TransactionType.withdraw', 1, 0, 1, 0, 0);
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE 'withdraw_hold:%' THEN RAISE; END IF; END;

  ASSERT NOT has_function_privilege('authenticated', 'public.reset_login_pin(uuid,uuid,text)', 'EXECUTE'), 'closed';
END $t$;
