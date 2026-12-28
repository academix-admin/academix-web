-- The copy's auth.users has no password column, and no bcrypt: a stand-in that, like it, gives the stored value back only for the same password.
DO $s$ BEGIN IF to_regprocedure('extensions.crypt(text,text)') IS NULL THEN
  CREATE FUNCTION extensions.crypt(p text, s text) RETURNS text LANGUAGE sql AS 'SELECT left(s, 7) || md5(p || left(s, 7))';
END IF; END $s$;
ALTER TABLE auth.users ADD COLUMN IF NOT EXISTS encrypted_password varchar;
DO $t$
DECLARE a uuid := pg_temp.u(1); r jsonb; i int; bad text;
BEGIN
  SET LOCAL session_replication_role = replica;
  INSERT INTO auth.users (id, email) VALUES (a, 'adaobi5@example.com') ON CONFLICT (id) DO NOTHING;
  UPDATE auth.users SET encrypted_password = extensions.crypt('Right1!', '$2a$04$7EqJtq98hPqEX7fNZaFWoO') WHERE id = a;
  UPDATE users_table SET users_username = '@ada', users_email = 'adaobi5@example.com', users_phone = '+2348012345678', users_login_type = 'UserLoginType.email' WHERE users_id = a;
  r := sign_in_contact('UserLoginType.username', '@ada', 'Right1!');
  IF r IS DISTINCT FROM '{"status":"SignIn.ok","type":"UserLoginType.email","contact":"adaobi5@example.com"}'::jsonb THEN RAISE EXCEPTION 'TEST right password: %', r; END IF;
  r := sign_in_contact('UserLoginType.phone', '+2348012345678', 'Right1!');
  IF r->>'contact' IS DISTINCT FROM 'adaobi5@example.com' THEN RAISE EXCEPTION 'TEST a phone typed for an email account: %', r; END IF;
  IF sign_in_contact('UserLoginType.username', '@ada', 'wrong')::text <> '{"status": "SignIn.wrong"}' OR sign_in_contact('UserLoginType.username', '@nobody', 'wrong')::text <> '{"status": "SignIn.wrong"}' THEN RAISE EXCEPTION 'TEST wrong and unknown differ'; END IF;
  FOR i IN 1..9 LOOP PERFORM sign_in_contact('UserLoginType.username', '@ada', 'wrong'); END LOOP;
  r := sign_in_contact('UserLoginType.username', '@ada', 'Right1!');
  IF r->>'status' <> 'SignIn.wait' THEN RAISE EXCEPTION 'TEST the 11th try went through: %', r; END IF;
  UPDATE sign_in_try_table SET at = now() - interval '16 minutes';
  IF sign_in_contact('UserLoginType.username', '@ada', 'Right1!')->>'status' <> 'SignIn.ok' THEN RAISE EXCEPTION 'TEST still waiting after 15 minutes'; END IF;
  IF EXISTS (SELECT 1 FROM sign_in_try_table WHERE who = md5('in:userlogintype.username@ada')) THEN RAISE EXCEPTION 'TEST the count did not start again'; END IF;
  -- An account with no password (Google) cannot be opened with an empty or any password.
  UPDATE auth.users SET encrypted_password = '' WHERE id = a;
  IF sign_in_contact('UserLoginType.username', '@ada', '-')->>'status' <> 'SignIn.wrong' THEN RAISE EXCEPTION 'TEST no password, let in'; END IF;

  r := recovery_contact('UserLoginType.username', '@ada');
  IF r->>'hint' IS DISTINCT FROM 'a•••5@example.com' OR (r->>'fits')::boolean OR r::text LIKE '%adaobi%' THEN RAISE EXCEPTION 'TEST hint: %', r; END IF;
  IF NOT (recovery_contact('UserLoginType.username', '@ada', ' AdaObi5@example.com ')->>'fits')::boolean OR (recovery_contact('UserLoginType.username', '@ada', 'other@example.com')->>'fits')::boolean THEN RAISE EXCEPTION 'TEST typed in full'; END IF;
  IF NOT (recovery_contact('UserLoginType.email', 'adaobi5@example.com')->>'fits')::boolean THEN RAISE EXCEPTION 'TEST a typed email'; END IF;
  IF recovery_contact('UserLoginType.phone', '+2348012345678')->>'status' <> 'Recovery.none' THEN RAISE EXCEPTION 'TEST a phone typed for an email account is not where the code goes'; END IF;
  UPDATE users_table SET users_login_type = 'UserLoginType.phone' WHERE users_id = a;
  IF recovery_contact('UserLoginType.username', '@ada')->>'hint' <> '+234 ••• 678' THEN RAISE EXCEPTION 'TEST phone hint'; END IF;

  SELECT string_agg(n, ' ') INTO bad FROM unnest(ARRAY['get_user_fields', 'charge_user_quiz_pool', 'get_refreshed_transaction', 'validate_quiz_pool_entry', '_sign_in_account']) n WHERE NOT _internal_path('/rpc/' || n);
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'TEST still open: %', bad; END IF;
  SELECT string_agg(n, ' ') INTO bad FROM unnest(ARRAY['sign_in_contact', 'recovery_contact', 'get_user_record', 'fetch_topics', 'get_user_login_record', 'staff_grant_role']) n WHERE _internal_path('/rpc/' || n);
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'TEST shut by mistake: %', bad; END IF;
  IF NOT guest_allowed_path('/rpc/sign_in_contact') OR NOT guest_allowed_path('/rpc/share_get_quiz') OR guest_allowed_path('/rpc/get_user_record') OR NOT consent_allowed_path('/rpc/sign_in_contact') THEN RAISE EXCEPTION 'TEST visitors'' list'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'topic_settings_table' AND policyname = 'ax_rpc_only_select' AND permissive = 'RESTRICTIVE') THEN RAISE EXCEPTION 'TEST marked topics still open'; END IF;
  IF has_function_privilege('anon', 'public._sign_in_account(text,text)', 'EXECUTE') OR NOT has_function_privilege('anon', 'public.sign_in_contact(text,text,text)', 'EXECUTE') OR has_table_privilege('anon', 'public.sign_in_try_table', 'SELECT') THEN RAISE EXCEPTION 'TEST who may ask'; END IF;
END $t$;
