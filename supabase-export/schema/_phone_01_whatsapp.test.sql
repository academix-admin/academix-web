-- Players 1 to 4 (seed.sql). Nothing is sent: the mirror's net.http_post only writes the request down.
CREATE TEMP SEQUENCE audit_seq; ALTER TABLE public.security_audit_log ALTER audit_id SET DEFAULT nextval('audit_seq');
-- The code of the newest request, read as WhatsApp would.
CREATE FUNCTION pg_temp.arrived() RETURNS text LANGUAGE sql AS $$ SELECT body #>> '{template,components,0,parameters,0,text}' FROM net.sent ORDER BY id DESC LIMIT 1 $$;
CREATE FUNCTION pg_temp.wrong() RETURNS text LANGUAGE sql AS $$ SELECT lpad(((pg_temp.arrived()::int + 1) % 1000000)::text, 6, '0') $$;
CREATE FUNCTION pg_temp.later(secs int) RETURNS void LANGUAGE sql AS $$ UPDATE personal.phone_code_table SET sent_at = sent_at - make_interval(secs => secs) $$;
DO $t$
DECLARE r jsonb; b jsonb; coin uuid := gen_random_uuid(); bank uuid := gen_random_uuid(); ok boolean; v_code text;
BEGIN
  ALTER TABLE users_table DROP CONSTRAINT users_table_language_id_fkey;
  UPDATE users_table SET users_phone = '+234800000000' || right(users_username, 1) WHERE users_id IN (SELECT pg_temp.u(g) FROM generate_series(1, 4) g);   -- the seed's are a digit short
  INSERT INTO auth.users (id) SELECT pg_temp.u(g) FROM generate_series(1, 4) g ON CONFLICT DO NOTHING;
  SET LOCAL session_replication_role = replica;
  INSERT INTO public.payment_profile_table (payment_profile_id, users_id, payment_method_id) VALUES (coin, pg_temp.u(1), gen_random_uuid()), (bank, pg_temp.u(1), gen_random_uuid());
  SET LOCAL session_replication_role = origin;

  -- Off: as before for everybody, and nothing is sent.
  PERFORM pg_temp.as_user(1);
  ASSERT _can_earn(pg_temp.u(1)), 'off: a number is enough';
  r := phone_state(); ASSERT NOT (r->>'on')::boolean AND NOT (r->>'proved')::boolean AND r->'waiting' = 'null'::jsonb, r::text;
  ASSERT phone_code_send('+2348000000001')->>'status' = 'Phone.off' AND NOT EXISTS (SELECT 1 FROM net.sent), 'off sends nothing';
  UPDATE platform_config_table SET config_value = 'true' WHERE config_key = 'phone_code_on';
  ASSERT phone_code_send('+2348000000001')->>'status' = 'Phone.off', 'no sender, no key: still nothing';
  UPDATE platform_config_table SET config_value = '555' WHERE config_key = 'phone_code_sender';
  INSERT INTO vault.decrypted_secrets VALUES ('whatsapp_token', 'KEY');

  -- On: an unproved number neither earns nor withdraws.
  ASSERT NOT _can_earn(pg_temp.u(1)), 'not proved yet';
  INSERT INTO platform_config_table (config_key, config_value) VALUES ('first_game', 'on') ON CONFLICT (config_key) DO UPDATE SET config_value = 'on';
  ASSERT first_game_offer()->>'status' = 'First.phone_needed', 'first game asks for it';
  ok := false;
  BEGIN
    INSERT INTO public.transaction_table (transaction_sender_amount, transaction_sender_rate, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_receiver_amount, transaction_fee, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount)
    VALUES (1, 1, coin, bank, 'TransactionType.withdraw', 1, 0, 1, 0, 0);
  EXCEPTION WHEN OTHERS THEN ok := SQLERRM = 'phone_needed'; END;
  ASSERT ok, 'no withdrawal';

  -- What cannot be a number here.
  ASSERT phone_code_send('+234800000000')->>'status' = 'Phone.invalid' AND phone_code_send('+44800000000001')->>'status' = 'Phone.invalid' AND phone_code_send('')->>'status' = 'Phone.invalid' AND phone_code_send(NULL)->>'status' = 'Phone.invalid', 'invalid';

  -- One code, in the shape WhatsApp asks for, kept only as a hash.
  r := phone_code_send('+234 800 000 0001', 'fr'); ASSERT r->>'status' = 'Phone.sent' AND r->>'phone' = '+2348000000001', r::text;
  SELECT body INTO b FROM net.sent ORDER BY id DESC LIMIT 1;
  v_code := pg_temp.arrived();
  ASSERT v_code ~ '^\d{6}$' AND b->>'to' = '2348000000001' AND b #>> '{template,language,code}' = 'fr' AND b #>> '{template,components,1,parameters,0,text}' = v_code, b::text;
  ASSERT (SELECT url LIKE '%/555/messages' AND headers->>'Authorization' = 'Bearer KEY' FROM net.sent ORDER BY id DESC LIMIT 1), 'to the right place';
  ASSERT NOT EXISTS (SELECT 1 FROM personal.phone_code_table x WHERE x::text LIKE '%' || v_code || '%'), 'the code is not kept';
  ASSERT NOT (r::text LIKE '%' || v_code || '%'), 'nor given back';
  ASSERT phone_state()->'waiting'->>'phone' = '+2348000000001', 'a reload finds it';
  r := phone_code_send('+2348000000001'); ASSERT r->>'status' = 'Phone.soon' AND (r->>'again_in')::int BETWEEN 1 AND 60, r::text;

  -- Somebody else cannot use it; wrong ones count down; five end it, even for the right one.
  PERFORM pg_temp.as_user(2);
  ASSERT phone_code_check(v_code)->>'status' = 'Phone.expired', 'only for whoever asked';
  PERFORM pg_temp.as_user(1);
  FOR i IN 1..4 LOOP r := phone_code_check(pg_temp.wrong()); ASSERT r->>'status' = 'Phone.wrong' AND (r->>'left')::int = 5 - i, i || r::text; END LOOP;
  ASSERT phone_code_check(pg_temp.wrong())->>'status' = 'Phone.expired' AND phone_code_check(v_code)->>'status' = 'Phone.expired', 'five tries';
  ASSERT phone_code_check(NULL)->>'status' = 'Phone.expired', 'nothing typed';

  -- An old one is over; the newest works, once.
  PERFORM pg_temp.later(61); ASSERT phone_code_send('+2348000000001')->>'status' = 'Phone.sent', 'second';
  v_code := pg_temp.arrived(); PERFORM pg_temp.later(601);
  ASSERT phone_code_check(v_code)->>'status' = 'Phone.expired' AND phone_state()->'waiting' = 'null'::jsonb, 'ten minutes';
  ASSERT phone_code_send('+2348000000001')->>'status' = 'Phone.sent', 'third';
  r := phone_code_check(' ' || pg_temp.arrived()); ASSERT r->>'status' = 'Phone.proved', r::text;
  ASSERT phone_code_check(pg_temp.arrived())->>'status' = 'Phone.expired', 'once';
  ASSERT _can_earn(pg_temp.u(1)) AND (phone_state()->>'proved')::boolean AND phone_code_send('+2348000000001')->>'status' = 'Phone.proved', 'proved';
  ASSERT first_game_offer()->>'status' <> 'First.phone_needed', 'the first game no longer asks';
  ASSERT EXISTS (SELECT 1 FROM security_audit_log WHERE event_type = 'phone.proved' AND users_id = pg_temp.u(1) AND detail->>'ends' = '0001'), 'written down';
  ok := true;
  BEGIN
    INSERT INTO public.transaction_table (transaction_sender_amount, transaction_sender_rate, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_receiver_amount, transaction_fee, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount)
    VALUES (1, 1, coin, bank, 'TransactionType.withdraw', 1, 0, 1, 0, 0);
  EXCEPTION WHEN OTHERS THEN ok := SQLERRM <> 'phone_needed'; END;
  ASSERT ok, 'withdrawals open';

  -- Changed without a code: the proof does not come along. Changed with one: the account has the new number.
  UPDATE users_table SET users_phone = '+2348000000099' WHERE users_id = pg_temp.u(1);
  ASSERT NOT _can_earn(pg_temp.u(1)), 'a new number is not proved';
  PERFORM pg_temp.later(61); ASSERT phone_code_send('+2348000000055')->>'status' = 'Phone.sent', 'fourth';
  r := phone_code_check(pg_temp.arrived());
  ASSERT r->>'status' = 'Phone.proved', 'moved: ' || r::text;
  ASSERT (SELECT users_phone = '+2348000000055' FROM users_table WHERE users_id = pg_temp.u(1)) AND _can_earn(pg_temp.u(1)), 'moved';

  -- One number, one account: said only to whoever has the code, and their own number stays as it was.
  PERFORM pg_temp.as_user(2);
  ASSERT phone_code_send('+2348000000055')->>'status' = 'Phone.sent', 'not said before the code';
  ASSERT phone_code_check(pg_temp.arrived())->>'status' = 'Phone.taken' AND NOT _can_earn(pg_temp.u(2)) AND (SELECT users_phone = '+2348000000002' FROM users_table WHERE users_id = pg_temp.u(2)), 'taken';

  -- Limits: 5 a day for a person, 5 to a number, everybody together; an account that signs in with its number keeps it.
  PERFORM pg_temp.as_user(3);
  FOR i IN 1..5 LOOP ASSERT phone_code_send('+234800000010' || i)->>'status' = 'Phone.sent', 'send ' || i; PERFORM pg_temp.later(61); END LOOP;
  ASSERT phone_code_send('+2348000000106')->>'status' = 'Phone.many', 'five a day each';
  PERFORM pg_temp.as_user(4);
  UPDATE personal.phone_code_table SET phone = '2348000000200' WHERE users_id = pg_temp.u(3);
  ASSERT phone_code_send('+2348000000200')->>'status' = 'Phone.many', 'five a day to a number';
  UPDATE platform_config_table SET config_value = '1' WHERE config_key = 'phone_code_daily';
  ASSERT phone_code_send('+2348000000201')->>'status' = 'Phone.later', 'the daily number';
  UPDATE platform_config_table SET config_value = '2000' WHERE config_key = 'phone_code_daily';
  UPDATE users_table SET users_login_type = 'UserLoginType.phone' WHERE users_id = pg_temp.u(4);
  ASSERT phone_code_send('+2348000000201')->>'status' = 'Phone.fixed', 'signs in with it';

  -- WhatsApp refusing the last three: said, and it opens again by itself.
  INSERT INTO net._http_response (id, status_code) SELECT request_id, 401 FROM personal.phone_code_table WHERE users_id = pg_temp.u(3);
  ASSERT phone_code_send('+2348000000004')->>'status' = 'Phone.down', 'down';
  PERFORM pg_temp.later(601);
  ASSERT phone_code_send('+2348000000004')->>'status' = 'Phone.sent', 'tried again';

  -- A visitor, and who may call what.
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.u(1), 'role', 'authenticated', 'is_anonymous', true)::text, true);
  ASSERT phone_code_send('+2348000000001')->>'status' = 'Phone.not_signed_in' AND phone_state()->>'status' = 'Phone.not_signed_in' AND phone_code_check('1')->>'status' = 'Phone.not_signed_in', 'visitors';
  ASSERT NOT has_function_privilege('anon', 'public.phone_code_send(text,text)', 'EXECUTE') AND has_function_privilege('authenticated', 'public.phone_code_send(text,text)', 'EXECUTE')
     AND NOT has_function_privilege('authenticated', 'public._phone_proved(uuid)', 'EXECUTE') AND NOT has_table_privilege('authenticated', 'personal.phone_code_table', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'personal.phone_proof_table', 'INSERT'), 'closed';
END $t$;
