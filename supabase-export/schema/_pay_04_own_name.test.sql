BEGIN;

INSERT INTO public.platform_config_table (config_key, config_value, config_note)
VALUES ('withdraw_name_match', 'on', 'Withdrawals only to bank accounts in the person''s own name (_pay_04, owner 23 Dec 2026). Set to off to switch the rule off.')
ON CONFLICT (config_key) DO NOTHING;

-- The words of a name: capitals, letters only, two letters or more, sorted and without repeats.
CREATE OR REPLACE FUNCTION public._name_words(p_name text)
 RETURNS text[]
 LANGUAGE sql IMMUTABLE
AS $f$
  SELECT coalesce(array_agg(DISTINCT w ORDER BY w), '{}')
    FROM unnest(regexp_split_to_array(upper(coalesce(p_name, '')), '[^A-Z]+')) AS w
   WHERE length(w) >= 2
$f$;

-- Every word of the registered name is a word of the account name (the bank may add more; initials never match).
CREATE OR REPLACE FUNCTION public._withdraw_name_ok(p_user_names text, p_account_name text)
 RETURNS boolean
 LANGUAGE sql IMMUTABLE
AS $f$
  SELECT cardinality(public._name_words(p_user_names)) > 0
     AND public._name_words(p_user_names) <@ regexp_split_to_array(upper(coalesce(p_account_name, '')), '[^A-Z]+')
$f$;

CREATE OR REPLACE FUNCTION public._withdraw_name_rule_on()
 RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $f$
  SELECT coalesce((SELECT lower(trim(config_value)) <> 'off' FROM public.platform_config_table WHERE config_key = 'withdraw_name_match'), true)
$f$;

-- For make_payment (service role): without a name, whether the rule applies and which account to read from
-- Flutterwave; with the name Flutterwave gave, whether it matches the person's registered name.
CREATE OR REPLACE FUNCTION public.withdraw_name_check(p_user_id uuid, p_profile_id uuid, p_account_name text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $f$
DECLARE v_checker text; v_code text; v_number text; v_names text;
BEGIN
  IF NOT public._withdraw_name_rule_on() THEN RETURN jsonb_build_object('on', false, 'ok', true); END IF;
  SELECT pm.payment_method_checker, pdt.bank_code, pdt.account_number INTO v_checker, v_code, v_number
    FROM payment_profile_table ppt
    JOIN payment_method_table pm ON pm.payment_method_id = ppt.payment_method_id
    LEFT JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
   WHERE ppt.payment_profile_id = p_profile_id AND ppt.users_id = p_user_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('on', true, 'ok', false, 'reason', 'not_yours'); END IF;
  IF v_checker <> 'PaymentMethod.bank_transfer' THEN RETURN jsonb_build_object('on', true, 'ok', true, 'reason', 'not_a_bank_account'); END IF;
  IF p_account_name IS NULL THEN
    RETURN jsonb_build_object('on', true, 'ok', NULL, 'bank_code', v_code, 'account_number', v_number);
  END IF;
  SELECT users_names INTO v_names FROM users_table WHERE users_id = p_user_id;
  RETURN jsonb_build_object('on', true, 'ok', public._withdraw_name_ok(v_names, p_account_name));
END $f$;

REVOKE ALL ON FUNCTION public.withdraw_name_check(uuid, uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.withdraw_name_check(uuid, uuid, text) TO service_role;
REVOKE ALL ON FUNCTION public._withdraw_name_rule_on() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._withdraw_name_rule_on() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.submit_or_update_user_profile(p_locale text, p_method_id uuid, p_profile_data jsonb, p_profile_type text, p_buy_status boolean DEFAULT false, p_sell_status boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result JSONB := '{"status": null, "payment_profile_details": null, "error": null, "called": "119"}';
    profile_details JSONB;
    method_checker TEXT;
    p_profile_id UUID;
    details_id UUID;
    p_buy_active BOOLEAN;
    p_sell_active BOOLEAN;
    old_sell_active BOOLEAN;
    old_buy_active BOOLEAN;
    p_country TEXT;
    all_networks JSONB[];
    n_phone TEXT;
    p_phone TEXT;
    p_network TEXT;
    p_email TEXT;
    n_fullname TEXT;
    p_fullname TEXT;
    p_private_account BOOLEAN;
    p_e_naira BOOLEAN;
    p_direct_debit BOOLEAN;
    p_bank_name TEXT;
    p_bank_code TEXT;
    p_account_number TEXT;
    p_opay BOOLEAN;
    can_insert BOOLEAN := FALSE;
BEGIN


    -- Check if we have valid types 
    IF p_profile_type <> 'ProfileType.buy' AND p_profile_type <> 'ProfileType.sell' AND p_profile_type <> 'ProfileType.both' THEN
        result := jsonb_set(result, '{status}', '"PaymentProfile.no_type"', false);
        RETURN result;
    END IF;
            
    -- This condition seems reversed - it returns if data IS NOT NULL
    IF p_profile_data IS NULL THEN
        result := jsonb_set(result, '{status}', '"PaymentProfile.no_entry"', false);
        RETURN result;
    END IF;

    SELECT ut.users_names, ut.users_email, ut.users_phone
    INTO n_fullname, p_email, n_phone
    FROM users_table ut
    WHERE ut.users_id = p_user_id;

    IF NOT FOUND THEN
        result := jsonb_set(result, '{status}', '"PaymentProfile.no_profile"', false);
        RETURN result;
    END IF;

    -- Check if the payment method exists
    SELECT pmt.payment_method_checker, pmt.payment_method_network, ct.country_two_iso_code INTO method_checker, all_networks, p_country
    FROM payment_method_table pmt
    LEFT JOIN payment_wallet_table pwt ON pwt.payment_wallet_id = pmt.payment_wallet_id
    LEFT JOIN country_table ct ON ct.country_id = pwt.country_id
    WHERE payment_method_id = p_method_id;

    IF method_checker IS NULL THEN
        result := jsonb_set(result, '{status}', '"PaymentProfile.no_method"', false);
        RETURN result;
    END IF;

    -- Insert details data based on the payment method
    CASE method_checker
        WHEN 'PaymentMethod.mobile_money' THEN
            p_fullname := n_fullname;
            p_network := (p_profile_data->>'network')::TEXT;
            p_phone := (p_profile_data->>'phone')::TEXT;
            can_insert := p_phone IS NOT NULL AND 
                     (all_networks IS NULL OR array_length(all_networks, 1) = 0 OR
                      EXISTS (
                         SELECT 1 
                         FROM unnest(all_networks) AS n 
                         WHERE LOWER(n->>'identity') = LOWER(p_network)
                      ));
        WHEN 'PaymentMethod.private_account' THEN
            p_phone := n_phone;
            p_fullname := n_fullname;
            p_private_account := (p_profile_data->>'private_account')::BOOLEAN;
            can_insert := p_phone IS NOT NULL AND p_private_account IS NOT NULL AND p_private_account = TRUE;
        WHEN 'PaymentMethod.e_naira' THEN
            p_fullname := n_fullname;
            p_phone := n_phone;
            p_e_naira := (p_profile_data->>'e_naira')::BOOLEAN;
            can_insert := p_phone IS NOT NULL AND p_e_naira IS NOT NULL AND p_e_naira = TRUE;
        WHEN 'PaymentMethod.direct_debit' THEN
            p_fullname := n_fullname;
            p_phone := n_phone;
            p_direct_debit := (p_profile_data->>'direct_debit')::BOOLEAN;
            can_insert := p_phone IS NOT NULL AND p_direct_debit IS NOT NULL AND p_direct_debit = TRUE;
        WHEN 'PaymentMethod.opay' THEN
            p_fullname := n_fullname;
            p_phone := n_phone;
            p_opay := (p_profile_data->>'opay')::BOOLEAN;
            can_insert := p_phone IS NOT NULL AND p_opay IS NOT NULL AND p_opay = TRUE;
        WHEN 'PaymentMethod.ussd' THEN
            p_fullname := n_fullname;
            p_phone := n_phone;
            p_bank_name := (p_profile_data->>'bank_name')::TEXT;
            p_bank_code := (p_profile_data->>'bank_code')::TEXT;
            can_insert := p_bank_name IS NOT NULL AND p_bank_code IS NOT NULL;
        WHEN 'PaymentMethod.bank_transfer' THEN
            p_fullname := (p_profile_data->>'fullname')::TEXT;
            p_phone := n_phone;
            p_bank_name := (p_profile_data->>'bank_name')::TEXT;
            p_bank_code := (p_profile_data->>'bank_code')::TEXT;
            p_account_number := (p_profile_data->>'account_number')::TEXT;
            can_insert :=  p_fullname IS NOT NULL AND p_bank_name IS NOT NULL AND p_bank_code IS NOT NULL AND p_account_number IS NOT NULL;
        -- More cases for other payment methods 
        ELSE
            -- Handle unsupported payment methods
            result := jsonb_set(result, '{status}', '"PaymentProfile.unsupported_method"', false);
            RETURN result;
    END CASE;

    IF can_insert = FALSE THEN 
        result := jsonb_set(result, '{status}', '"PaymentProfile.incomplete_data"', false);
        RETURN result;
    END IF;

    -- _pay_04: a withdrawal account must be in the person's own name (switch: withdraw_name_match).
    IF method_checker = 'PaymentMethod.bank_transfer'
       AND (p_profile_type = 'ProfileType.sell' OR (p_profile_type = 'ProfileType.both' AND p_sell_status))
       AND public._withdraw_name_rule_on()
       AND NOT public._withdraw_name_ok(n_fullname, p_fullname) THEN
        result := jsonb_set(result, '{status}', '"PaymentProfile.name_mismatch"', false);
        RETURN result;
    END IF;

    -- Get profile data based on the payment method extraction
    CASE method_checker
        WHEN 'PaymentMethod.mobile_money' THEN
            SELECT ppt.payment_profile_id, ppt.payment_profile_buy_active, ppt.payment_profile_sell_active
            INTO p_profile_id, old_buy_active, old_sell_active
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE pdt.phone = p_phone
            AND ppt.users_id = p_user_id
            AND ppt.payment_method_id = p_method_id;  -- _pay_03: this method's account only
        WHEN 'PaymentMethod.private_account' THEN
            SELECT ppt.payment_profile_id, ppt.payment_profile_buy_active, ppt.payment_profile_sell_active
            INTO p_profile_id, old_buy_active, old_sell_active
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE pdt.private_account = TRUE
            AND ppt.users_id = p_user_id
            AND ppt.payment_method_id = p_method_id;  -- _pay_03: this method's account only
        WHEN 'PaymentMethod.e_naira' THEN
            SELECT ppt.payment_profile_id, ppt.payment_profile_buy_active, ppt.payment_profile_sell_active
            INTO p_profile_id, old_buy_active, old_sell_active
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE pdt.e_naira = TRUE
            AND ppt.users_id = p_user_id
            AND ppt.payment_method_id = p_method_id;  -- _pay_03: this method's account only
        WHEN 'PaymentMethod.direct_debit' THEN
            SELECT ppt.payment_profile_id, ppt.payment_profile_buy_active, ppt.payment_profile_sell_active
            INTO p_profile_id, old_buy_active, old_sell_active
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE pdt.direct_debit = TRUE
            AND ppt.users_id = p_user_id
            AND ppt.payment_method_id = p_method_id;  -- _pay_03: this method's account only
        WHEN 'PaymentMethod.opay' THEN
            SELECT ppt.payment_profile_id, ppt.payment_profile_buy_active, ppt.payment_profile_sell_active
            INTO p_profile_id, old_buy_active, old_sell_active
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE pdt.opay = TRUE
            AND ppt.users_id = p_user_id
            AND ppt.payment_method_id = p_method_id;  -- _pay_03: this method's account only
        WHEN 'PaymentMethod.ussd' THEN
            SELECT ppt.payment_profile_id, ppt.payment_profile_buy_active, ppt.payment_profile_sell_active
            INTO p_profile_id, old_buy_active, old_sell_active
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE pdt.bank_code = p_bank_code
            AND ppt.users_id = p_user_id
            AND ppt.payment_method_id = p_method_id;  -- _pay_03: this method's account only
        WHEN 'PaymentMethod.bank_transfer' THEN
            SELECT ppt.payment_profile_id, ppt.payment_profile_buy_active, ppt.payment_profile_sell_active
            INTO p_profile_id, old_buy_active, old_sell_active
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE pdt.bank_code = p_bank_code AND pdt.account_number = p_account_number
            AND ppt.users_id = p_user_id
            AND ppt.payment_method_id = p_method_id;  -- _pay_03: this method's account only
        -- More cases for other payment methods 
        ELSE
            -- Handle unsupported payment methods
            result := jsonb_set(result, '{status}', '"PaymentProfile.unsupported_method"', false);
            RETURN result;
    END CASE;

    -- Insert or update the profile
    IF p_profile_id IS NULL THEN
        IF p_profile_type = 'ProfileType.buy' THEN 
            p_buy_active := p_buy_status;
            p_sell_active := FALSE;
        ELSIF p_profile_type = 'ProfileType.sell' THEN 
            p_buy_active := FALSE;
            p_sell_active := p_sell_status;
        ELSE 
            p_buy_active := p_buy_status;
            p_sell_active := p_sell_status; 
        END IF;

        INSERT INTO payment_details_table(
            phone,
            network,
            email,
            fullname,
            country,
            private_account,
            e_naira,
            direct_debit,
            bank_code,
            bank_name,
            opay,
            account_number
        ) VALUES (
            p_phone,
            p_network,
            p_email,
            p_fullname,
            p_country,
            p_private_account,
            p_e_naira,
            p_direct_debit,
            p_bank_code,
            p_bank_name,
            p_opay,
            p_account_number
        ) RETURNING payment_details_id INTO details_id;

        -- Insert the profile data into the payment profile table
        INSERT INTO payment_profile_table (
            payment_profile_buy_active,
            payment_profile_sell_active,
            payment_method_id,
            users_id,
            payment_details_id
        ) VALUES (
            p_buy_active,
            p_sell_active,
            p_method_id,
            p_user_id,
            details_id
        ) RETURNING payment_profile_id INTO p_profile_id;

        -- Get the profile details   
        SELECT jsonb_build_object(
            'payment_profile_id', ppt.payment_profile_id,
            'sort_created_id',ppt.sort_created_id,
            'payment_method_id', ppt.payment_method_id,
            'payment_details', to_jsonb(pdt) - 'payment_details_id',
            'users_id', ppt.users_id
        ) INTO profile_details
        FROM payment_profile_table ppt
        JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
        WHERE ppt.payment_profile_id = p_profile_id;
            
    ELSE
        IF p_profile_type = 'ProfileType.buy' THEN 
            p_buy_active := p_buy_status;
            p_sell_active := old_sell_active;
        ELSIF p_profile_type = 'ProfileType.sell' THEN 
            p_buy_active := old_buy_active;
            p_sell_active := p_sell_status;
        ELSE 
            p_buy_active := p_buy_status;
            p_sell_active := p_sell_status;           
        END IF;

        -- Update the profile if it exists and either buy or sell was previously inactive
        IF old_buy_active <> p_buy_active OR old_sell_active <> p_sell_active THEN
            UPDATE payment_profile_table ppt
            SET payment_profile_buy_active = p_buy_active,
                payment_profile_sell_active = p_sell_active
            WHERE payment_profile_id = p_profile_id;
                
            -- Get the updated profile details
            SELECT jsonb_build_object(
                'payment_profile_id', ppt.payment_profile_id,
                'sort_created_id',ppt.sort_created_id,
                'payment_method_id', ppt.payment_method_id,
                'payment_details', to_jsonb(pdt) - 'payment_details_id',
                'users_id', ppt.users_id
            ) INTO profile_details
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE ppt.payment_profile_id = p_profile_id;
        ELSE
            -- _pay_03: already saved with these switches. Answer with the account, not an error.
            SELECT jsonb_build_object(
                'payment_profile_id', ppt.payment_profile_id,
                'sort_created_id',ppt.sort_created_id,
                'payment_method_id', ppt.payment_method_id,
                'payment_details', to_jsonb(pdt) - 'payment_details_id',
                'users_id', ppt.users_id
            ) INTO profile_details
            FROM payment_profile_table ppt
            JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
            WHERE ppt.payment_profile_id = p_profile_id;
        END IF;
    END IF;

    -- Check if the insertion or update was successful
    IF profile_details IS NULL THEN
        result := jsonb_set(result, '{status}', '"PaymentProfile.failed"', false);
    ELSE
        result := jsonb_set(result, '{status}', '"PaymentProfile.success"', false);
        result := jsonb_set(result, '{payment_profile_details}', profile_details, false);
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        -- Catch unexpected errors and update the result
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"PaymentProfile.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_user_fullname(p_locale text, p_fullname text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result JSONB := '{"status": null, "profile_value": null, "error": null}';
    updated_name TEXT;
BEGIN

    -- Validate required parameters
    IF p_user_id IS NULL OR p_fullname IS NULL OR p_fullname = '' THEN
        result := jsonb_set(result, '{status}', '"ProfileStatus.invalid_parameters"', false);
        RETURN result;
    END IF;

    -- _pay_04: with a withdrawal account saved, the name is locked (only a change of case or spacing passes),
    -- or anyone could rename to match someone else's account. Off with the withdraw_name_match switch.
    IF public._withdraw_name_rule_on()
       AND EXISTS (SELECT 1 FROM payment_profile_table ppt JOIN payment_method_table pm ON pm.payment_method_id = ppt.payment_method_id
                   WHERE ppt.users_id = p_user_id AND ppt.payment_profile_sell_active AND pm.payment_method_checker = 'PaymentMethod.bank_transfer')
       AND public._name_words(p_fullname) IS DISTINCT FROM public._name_words((SELECT users_names FROM users_table WHERE users_id = p_user_id)) THEN
        result := jsonb_set(result, '{status}', '"ProfileStatus.name_locked"', false);
        RETURN result;
    END IF;

    -- Update the full name
    UPDATE users_table 
    SET users_names = p_fullname 
    WHERE users_id = p_user_id
    RETURNING users_names INTO updated_name;

    -- Check if any row was actually updated
    IF NOT FOUND THEN
        result := jsonb_set(result, '{status}', '"ProfileStatus.user_not_found"', false);
        RETURN result;
    END IF;

    result := jsonb_set(result, '{status}', '"ProfileStatus.success"', false);
    result := jsonb_set(result, '{profile_value}', to_jsonb(updated_name), false);
    
    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"ProfileStatus.error"', false);
        RETURN result;
END;
$function$;

DO $t$ DECLARE v_u uuid; v_names text; v_bt uuid; v_prof uuid; r jsonb;
BEGIN
  -- The rule itself.
  IF NOT _withdraw_name_ok('Irekanmi Ajibewa', 'IREKANMI JOHNSON AJIBEWA') THEN RAISE EXCEPTION 'TEST middle name added should pass'; END IF;
  IF NOT _withdraw_name_ok('ajibewa irekanmi', 'IREKANMI JOHNSON AJIBEWA') THEN RAISE EXCEPTION 'TEST order should not matter'; END IF;
  IF _withdraw_name_ok('Irekanmi Ajibewa', 'Flutterwave/Oluwapelumi Ajayi') THEN RAISE EXCEPTION 'TEST another person passed'; END IF;
  IF _withdraw_name_ok('Christiana Olanike Ajibewa', 'CHRISTIANA O. A.') THEN RAISE EXCEPTION 'TEST initials passed'; END IF;
  IF _withdraw_name_ok('Irekanmi Johnson Ajibewa', 'IREKANMI AJIBEWA') THEN RAISE EXCEPTION 'TEST a missing registered word passed'; END IF;
  IF _withdraw_name_ok('', 'ANY NAME') THEN RAISE EXCEPTION 'TEST an empty registered name passed'; END IF;

  -- A user with a withdrawal account.
  SELECT ppt.users_id, ppt.payment_method_id, ppt.payment_profile_id INTO v_u, v_bt, v_prof
    FROM payment_profile_table ppt JOIN payment_method_table pm ON pm.payment_method_id = ppt.payment_method_id
   WHERE pm.payment_method_checker = 'PaymentMethod.bank_transfer' AND ppt.payment_profile_sell_active LIMIT 1;
  SELECT users_names INTO v_names FROM users_table WHERE users_id = v_u;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_u, 'role', 'authenticated')::text, true);

  -- 1. Saving a withdrawal account in another name: refused; in their own name: passes the rule.
  r := submit_or_update_user_profile('en', v_bt, jsonb_build_object('fullname', 'SOMEONE ELSE ENTIRELY', 'bank_name', 'T', 'bank_code', '999', 'account_number', '0000000001'), 'ProfileType.sell', false, true);
  IF r->>'status' <> 'PaymentProfile.name_mismatch' THEN RAISE EXCEPTION 'TEST another name saved: %', r; END IF;
  r := submit_or_update_user_profile('en', v_bt, jsonb_build_object('fullname', upper(v_names) || ' EXTRA', 'bank_name', 'T', 'bank_code', '999', 'account_number', '0000000002'), 'ProfileType.sell', false, true);
  IF r->>'status' <> 'PaymentProfile.success' THEN RAISE EXCEPTION 'TEST own name refused: %', r; END IF;

  -- 2. The payout check: the account to read, then the verdict.
  r := withdraw_name_check(v_u, v_prof);
  IF NOT (r->>'on')::boolean OR r->>'bank_code' IS NULL OR r->>'account_number' IS NULL THEN RAISE EXCEPTION 'TEST check without name: %', r; END IF;
  IF (withdraw_name_check(v_u, v_prof, 'NOBODY KNOWN')->>'ok')::boolean THEN RAISE EXCEPTION 'TEST payout to another name allowed'; END IF;
  IF NOT (withdraw_name_check(v_u, v_prof, v_names)->>'ok')::boolean THEN RAISE EXCEPTION 'TEST payout to own name refused'; END IF;
  IF (withdraw_name_check(gen_random_uuid(), v_prof, v_names)->>'ok')::boolean THEN RAISE EXCEPTION 'TEST someone else''s account passed'; END IF;

  -- 3. Renaming with a withdrawal account: locked; a change of case passes.
  r := update_user_fullname('en', 'Totally New Person');
  IF r->>'status' <> 'ProfileStatus.name_locked' THEN RAISE EXCEPTION 'TEST rename not locked: %', r; END IF;
  r := update_user_fullname('en', lower(v_names));
  IF r->>'status' <> 'ProfileStatus.success' THEN RAISE EXCEPTION 'TEST change of case refused: %', r; END IF;

  -- The switch off: everything as before.
  UPDATE platform_config_table SET config_value = 'off' WHERE config_key = 'withdraw_name_match';
  r := submit_or_update_user_profile('en', v_bt, jsonb_build_object('fullname', 'SOMEONE ELSE ENTIRELY', 'bank_name', 'T', 'bank_code', '999', 'account_number', '0000000003'), 'ProfileType.sell', false, true);
  IF r->>'status' <> 'PaymentProfile.success' THEN RAISE EXCEPTION 'TEST switch off still refused: %', r; END IF;
  IF (withdraw_name_check(v_u, v_prof, 'NOBODY KNOWN')->>'on')::boolean THEN RAISE EXCEPTION 'TEST switch off still on'; END IF;
  r := update_user_fullname('en', 'Totally New Person');
  IF r->>'status' <> 'ProfileStatus.success' THEN RAISE EXCEPTION 'TEST switch off rename refused: %', r; END IF;
  RAISE EXCEPTION 'DRYRUN_OK rule, save, payout check, rename lock, switch off';
END $t$;
ROLLBACK;
