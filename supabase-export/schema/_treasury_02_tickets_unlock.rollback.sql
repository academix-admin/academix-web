BEGIN;
DROP TRIGGER IF EXISTS credit_seat_open ON public.transaction_table;
DROP TRIGGER IF EXISTS credit_seat_refund ON public.transaction_table;
DROP TRIGGER IF EXISTS credit_seat_settle ON public.pools_members_table;
CREATE OR REPLACE FUNCTION public.reward_user(p_user_id uuid, p_locale text, p_country text, p_gender text, p_age text, p_title text, p_reward_id uuid, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    result JSONB := '{"status": null, "redeem_code": null, "value": null, "transaction_id": null, "error": null, "called": "718"}';
    reward_record RECORD;
    expire_time TIMESTAMPTZ;
    redeem_code JSONB;
    transaction_details JSONB;
    receiver_profile JSONB;
    sender_profile JSONB;
    response_status TEXT;
    transaction_id_text TEXT;
    paid_amount NUMERIC;
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    -- Validate required parameters
    IF p_user_id IS NULL OR p_reward_id IS NULL THEN
        result := jsonb_set(result, '{status}', '"RewardStatus.invalid_parameters"', false);
        RETURN result;
    END IF;

    -- Step 1: Retrieve the reward
    SELECT rt.* INTO reward_record
    FROM reward_table rt
    WHERE rt.reward_id = p_reward_id;

    IF NOT FOUND THEN
        result := jsonb_set(result, '{status}', '"RewardStatus.not_found"', false);
        RETURN result;
    END IF;

    IF reward_record.reward_value <= 0 THEN 
        result := jsonb_set(result, '{status}', '"RewardStatus.in_active"', false);
        RETURN result;
    END IF;

    -- Set expiration if applicable
    IF COALESCE(reward_record.reward_expires_hour, 0) > 0 THEN 
        expire_time := NOW() + reward_record.reward_expires_hour * INTERVAL '1 hour';
    END IF;   

    -- Handle different reward types
    CASE reward_record.reward_type
        WHEN 'RewardType.redeem_code' THEN 
            SELECT create_reward_redeem_code(
                   p_user_id, 
                   reward_record.reward_value,
                   p_title,
                   expire_time,
                   p_source
                   ) INTO redeem_code;
                   
            IF redeem_code IS NOT NULL THEN 
                result := jsonb_set(result, '{value}', to_jsonb(reward_record.reward_value), false);
                result := jsonb_set(result, '{redeem_code}', redeem_code, false);
                result := jsonb_set(result, '{status}', '"RewardStatus.success"', false); 
            ELSE 
                result := jsonb_set(result, '{status}', '"RewardStatus.failed"', false);        
            END IF;

        WHEN 'RewardType.academix_coin' THEN
            -- Set payment amount
            paid_amount := ABS(reward_record.reward_value);
            
            -- Get receiver profile (user)
            SELECT * INTO receiver_profile FROM create_or_get_academix_profile(p_user_id);
            
            -- Get sender profile (academix)
            SELECT * INTO sender_profile FROM create_or_get_wallet_profile(p_user_id, p_locale, p_country, p_gender, p_age);
            
            IF sender_profile IS NOT NULL AND receiver_profile IS NOT NULL THEN
                -- Make payment
                SELECT * INTO transaction_details FROM make_payment(
                    p_user_id, 
                    (sender_profile->>'payment_profile_id')::UUID,
                    (receiver_profile->>'payment_profile_id')::UUID,
                    paid_amount,
                    'TransactionType.participation',
                    p_locale,
                    p_country,
                    p_gender,
                    p_age,
                    ''
                );
                
                -- Check transaction details
                IF transaction_details IS NOT NULL THEN
                    response_status := transaction_details->>'status';
                    transaction_id_text := transaction_details->'transaction_details'->>'transaction_id';
                    
                    IF response_status = 'Payment.success' AND transaction_id_text IS NOT NULL THEN  
                        result := jsonb_set(result, '{value}', to_jsonb(reward_record.reward_value), false);
                        result := jsonb_set(result, '{status}', '"RewardStatus.success"', false);
                        result := jsonb_set(result, '{transaction_id}', to_jsonb(transaction_id_text), false);
                    ELSE 
                        result := jsonb_set(result, '{status}', '"RewardStatus.failed"', false);
                    END IF;
                ELSE   
                    result := jsonb_set(result, '{status}', '"RewardStatus.failed"', false);
                END IF;
            ELSE
                result := jsonb_set(result, '{status}', '"RewardStatus.profile_error"', false);
            END IF;
            
        ELSE
            result := jsonb_set(result, '{status}', '"RewardStatus.unknown_type"', false);
    END CASE;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"RewardStatus.error"', false);
        RETURN result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.handle_user_payment(p_user_id uuid, p_sender_profile_id uuid, p_receiver_profile_id uuid, p_amount numeric, p_type text, p_locale text, p_country text, p_gender text, p_age text, p_payment_session_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    -- Result object
    result JSONB := jsonb_build_object(
        'status', null,
        'error', null,
        'transaction_details', null,
        'transfer_profile', null,
        'transfer_method', null,
        'transfer_type', null,
        'transfer_amount', null,
        'transfer_currency', null,
        'transfer_reference', null,
        'transfer_time_out', null
    );

    -- Constants
    main_wallet CONSTANT TEXT := 'PaymentMethod.academix_coin';

    -- Profile and wallet info
    has_main_wallet BOOLEAN;
    transfer_method TEXT;
    transfer_time_out INT;
    s_user_id UUID;
    r_user_id UUID;
    s_method TEXT;
    r_method TEXT;
    s_sell_rate NUMERIC;
    s_buy_rate NUMERIC;
    s_min NUMERIC;
    s_currency TEXT;
    r_sell_rate NUMERIC;
    r_buy_rate NUMERIC;
    r_min NUMERIC;
    r_currency TEXT;

    -- SENDER
    s_details_id UUID;
    s_wallet_id UUID;
    s_wallet_identity TEXT;
    s_method_id UUID;
    s_method_identity JSONB;
    s_time_out INT;
    s_wallet_rate_type TEXT;
    s_wallet_fee NUMERIC;
    s_fee_flat NUMERIC;  -- flat floor for RateType.FUNCTION (buy/top-up)

    -- RECEIVER
    r_details_id UUID;
    r_wallet_id UUID;
    r_wallet_identity TEXT;
    r_method_id UUID;
    r_method_identity JSONB;
    r_time_out INT;
    r_wallet_rate_type TEXT;
    r_wallet_fee NUMERIC;
    r_fee_flat NUMERIC;  -- flat floor for RateType.FUNCTION (sell/withdraw)

    -- Balance
    balance_amount NUMERIC;
    referral_block TIMESTAMPTZ;
    new_balance NUMERIC;

    -- Transaction
    which_account TEXT;
    transfer_amount NUMERIC;
    transfer_currency TEXT;
    transfer_reference TEXT;
    transfer_profile JSONB;
    debit_type TEXT := 'none';
    insert_fee NUMERIC;
    insert_sender_amount NUMERIC;
    insert_receiver_amount NUMERIC;
    insert_sender_rate NUMERIC;
    insert_receiver_rate NUMERIC;
    insert_sender_status TEXT;
    insert_receiver_status TEXT;
    transaction_details JSONB;
    sender_reference TEXT;
    receiver_reference TEXT;
    sender_details JSONB;
    receiver_details JSONB;

BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    -- [1] Validate amount
    IF p_amount <= 0 THEN
        result := jsonb_set(result, '{status}', '"Payment.invalid_amount"');
        RETURN result;
    END IF;

    -- [2] Load sender/receiver data
    SELECT 
        sender_profile.users_id,
        sender_method.payment_method_checker,
        sender_wallet.payment_wallet_buy_rate,
        sender_wallet.payment_wallet_sell_rate,
        sender_wallet.payment_wallet_buy_min,
        sender_wallet.payment_wallet_currency,
        sender_profile.payment_details_id,
        sender_wallet.payment_wallet_id,
        sender_wallet.payment_wallet_identity,
        sender_wallet.payment_wallet_buy_rate_type,
        sender_wallet.payment_wallet_buy_fee,
        sender_wallet.payment_wallet_buy_fee_flat,   -- FIX: populate s_fee_flat
        sender_method.payment_method_id,
        sender_method.payment_method_identity,
        sender_method.payment_method_time_out,

        receiver_profile.users_id,
        receiver_method.payment_method_checker,
        receiver_wallet.payment_wallet_buy_rate,
        receiver_wallet.payment_wallet_sell_rate,
        receiver_wallet.payment_wallet_buy_min,
        receiver_wallet.payment_wallet_currency,
        receiver_profile.payment_details_id,
        receiver_wallet.payment_wallet_id,
        receiver_wallet.payment_wallet_identity,
        receiver_wallet.payment_wallet_sell_rate_type,
        receiver_wallet.payment_wallet_sell_fee,
        receiver_wallet.payment_wallet_sell_fee_flat,  -- FIX: populate r_fee_flat
        receiver_method.payment_method_id,
        receiver_method.payment_method_identity,
        receiver_method.payment_method_time_out

    INTO
        -- sender
        s_user_id, s_method, s_buy_rate, s_sell_rate, s_min, s_currency,
        s_details_id, s_wallet_id, s_wallet_identity, s_wallet_rate_type, s_wallet_fee, s_fee_flat,
        s_method_id, s_method_identity, s_time_out,

        -- receiver
        r_user_id, r_method, r_buy_rate, r_sell_rate, r_min, r_currency,
        r_details_id, r_wallet_id, r_wallet_identity, r_wallet_rate_type, r_wallet_fee, r_fee_flat,
        r_method_id, r_method_identity, r_time_out

    FROM 
        payment_profile_table sender_profile
        LEFT JOIN payment_method_table sender_method 
            ON sender_method.payment_method_id = sender_profile.payment_method_id
        LEFT JOIN payment_wallet_table sender_wallet
            ON sender_wallet.payment_wallet_id = sender_method.payment_wallet_id,
        payment_profile_table receiver_profile
        LEFT JOIN payment_method_table receiver_method
            ON receiver_method.payment_method_id = receiver_profile.payment_method_id
        LEFT JOIN payment_wallet_table receiver_wallet
            ON receiver_wallet.payment_wallet_id = receiver_method.payment_wallet_id
    WHERE
        sender_profile.payment_profile_id = p_sender_profile_id
        AND receiver_profile.payment_profile_id = p_receiver_profile_id;

    IF NOT FOUND THEN
        result := jsonb_set(result, '{status}', '"Payment.profile_not_found"');
        RETURN result;
    END IF;

    -- [3] Access control
    IF r_user_id <> p_user_id AND s_user_id <> p_user_id THEN
        result := jsonb_set(result, '{status}', '"Payment.not_allowed"');
        RETURN result;
    END IF;

    -- [4] Validate wallet fields
    IF s_currency IS NULL OR r_currency IS NULL OR s_buy_rate IS NULL OR r_buy_rate IS NULL THEN
        result := jsonb_set(result, '{status}', '"Payment.incomplete_wallet_data"');
        RETURN result;
    END IF;

    -- [6] Get balance
    SELECT COALESCE(users_balance_amount, 0.0), users_balance_referral_block
    INTO balance_amount, referral_block
    FROM personal.users_balance_table
    WHERE users_id = p_user_id
    FOR UPDATE;

    -- [7] Transaction logic
    has_main_wallet := (s_method = main_wallet AND r_method = main_wallet);
    CASE p_type
        WHEN 'TransactionType.quiz' THEN
            IF s_user_id = p_user_id AND has_main_wallet = TRUE THEN 
                new_balance := balance_amount - p_amount;
                insert_sender_amount := -p_amount;
                insert_receiver_amount := p_amount;
                insert_sender_rate := 1.0;
                insert_receiver_rate := 1.0;
                insert_fee := 0.0;
                transfer_amount := p_amount;
                insert_sender_status := 'TransactionStatus.success';
                insert_receiver_status := 'TransactionStatus.pending';
                debit_type := 'normal';
                which_account := 'sender';
                transfer_method := s_method;
                transfer_time_out := s_time_out;
            END IF;

        WHEN 'TransactionType.participation' THEN
            IF r_user_id = p_user_id AND has_main_wallet = TRUE THEN 
                new_balance := balance_amount + p_amount;
                insert_sender_amount := -p_amount;
                insert_receiver_amount := p_amount;
                insert_sender_rate := 1.0;
                insert_receiver_rate := 1.0;
                insert_fee := 0.0;
                transfer_amount := p_amount;
                insert_sender_status := 'TransactionStatus.success';
                insert_receiver_status := 'TransactionStatus.success';
                which_account := 'receiver';
                transfer_method := r_method;
                transfer_time_out := r_time_out;
            END IF;

        WHEN 'TransactionType.top_up' THEN
            IF s_user_id = p_user_id AND s_details_id IS NOT NULL AND has_main_wallet = FALSE AND r_method = main_wallet THEN
                -- FIX: pass s_fee_flat so RateType.FUNCTION is evaluated correctly
                insert_fee := calculate_amount_with_fee(p_amount, s_wallet_rate_type, s_wallet_fee, s_fee_flat);
                new_balance := balance_amount + (s_buy_rate * p_amount);
                insert_sender_amount := p_amount;
                transfer_amount := p_amount + insert_fee;
                insert_receiver_amount := (s_buy_rate * p_amount);
                insert_sender_rate := s_buy_rate;
                insert_receiver_rate := r_buy_rate;
                insert_sender_status := 'TransactionStatus.pending';
                insert_receiver_status := 'TransactionStatus.pending';
                which_account := 'sender';
                transfer_method := s_method;
                transfer_time_out := s_time_out;
            END IF;


        WHEN 'TransactionType.buy_in' THEN
            IF s_user_id = p_user_id AND s_details_id IS NOT NULL AND has_main_wallet = FALSE AND r_method = main_wallet THEN
                -- FIX: pass s_fee_flat so RateType.FUNCTION is evaluated correctly
                insert_fee := calculate_amount_with_fee(p_amount, s_wallet_rate_type, s_wallet_fee, s_fee_flat);
                new_balance := balance_amount + (s_buy_rate * p_amount);
                insert_sender_amount := p_amount;
                transfer_amount := p_amount + insert_fee;
                insert_receiver_amount := (s_buy_rate * p_amount);
                insert_sender_rate := s_buy_rate;
                insert_receiver_rate := r_buy_rate;
                insert_sender_status := 'TransactionStatus.pending';
                insert_receiver_status := 'TransactionStatus.pending';
                which_account := 'sender';
                transfer_method := s_method;
                transfer_time_out := s_time_out;
            END IF;

        WHEN 'TransactionType.withdraw' THEN
            IF r_user_id = p_user_id AND r_details_id IS NOT NULL AND has_main_wallet = FALSE AND s_method = main_wallet THEN
                -- FIX: pass r_fee_flat so RateType.FUNCTION is evaluated correctly
                insert_fee := calculate_amount_with_fee(p_amount, r_wallet_rate_type, r_wallet_fee, r_fee_flat) * r_sell_rate;
                new_balance := balance_amount - (r_sell_rate * p_amount) - insert_fee;
                insert_sender_amount := ((r_sell_rate * p_amount)) * -1;
                insert_receiver_amount := p_amount;
                transfer_amount := p_amount;
                insert_sender_rate := r_sell_rate;
                insert_receiver_rate := s_sell_rate;
                insert_sender_status := 'TransactionStatus.pending';
                insert_receiver_status := 'TransactionStatus.pending';
                debit_type := 'risk';
                which_account := 'receiver';
                transfer_method := r_method;
                transfer_time_out := r_time_out;
            END IF;

        ELSE
            result := jsonb_set(result, '{status}', '"Payment.invalid_transaction_type"');
            RETURN result;
    END CASE;

    -- [8] Balance checks
    IF (debit_type = 'normal' OR debit_type = 'risk') AND new_balance < 0 THEN
        result := jsonb_set(result, '{status}', '"Payment.insufficient_balance"');
        RETURN result;
    END IF;

    IF debit_type = 'risk' AND referral_block IS NOT NULL 
    -- AND referral_block >= NOW() 
    THEN 
        result := jsonb_set(result, '{status}', '"Payment.temporary_block"');
        RETURN result;
    END IF;

    -- [9] Execute transaction
    IF insert_sender_amount IS NOT NULL AND insert_receiver_amount IS NOT NULL AND insert_fee IS NOT NULL
       AND insert_sender_rate > 0 AND insert_receiver_rate > 0 AND transfer_amount > 0 THEN

        -- GET DETAILS
        -- Sender
        SELECT to_jsonb(payment_details_table) - 'payment_details_id' 
        INTO sender_details
        FROM payment_details_table     
        WHERE payment_details_id = s_details_id;

        -- Receiver
        SELECT to_jsonb(payment_details_table) - 'payment_details_id' 
        INTO receiver_details
        FROM payment_details_table     
        WHERE payment_details_id = r_details_id;

        INSERT INTO transaction_table (
            transaction_sender_amount,
            transaction_receiver_amount,
            transaction_sender_status,
            transaction_receiver_status,
            transaction_sender_rate,
            transaction_receiver_rate,
            transaction_fee,
            transaction_type,
            payment_profile_sender_id,
            payment_profile_receiver_id,
            users_balance_old_amount,
            users_balance_new_amount
        ) VALUES (
            insert_sender_amount,
            insert_receiver_amount,
            insert_sender_status,
            insert_receiver_status,
            insert_sender_rate,
            insert_receiver_rate,
            insert_fee,
            p_type,
            p_sender_profile_id,
            p_receiver_profile_id,
            balance_amount,
            new_balance
        )
        RETURNING jsonb_build_object(
            'transaction_id', transaction_id,
            'transaction_created_at', transaction_created_at,
            'transaction_sender_amount', transaction_sender_amount,
            'transaction_receiver_amount', transaction_receiver_amount,
            'transaction_sender_rate', transaction_sender_rate,
            'transaction_receiver_rate', transaction_receiver_rate,
            'transaction_fee', transaction_fee,
            'transaction_type', transaction_type,
            'transaction_sender_status', transaction_sender_status,
            'transaction_receiver_status', transaction_receiver_status,
            'transaction_sender_reference', transaction_sender_reference,
            'payment_profile_sender_details', jsonb_build_object(
                'users_details', jsonb_build_object(
                    'users_id', s_user_id,
                    'users_names', (
                        SELECT COALESCE(sut.users_names, (SELECT translation FROM translate(s_method_identity, p_locale)))
                        FROM users_table sut
                        WHERE sut.users_id = s_user_id
                    ),
                    'payment_details', sender_details
                ),
                'payment_wallet_details', jsonb_build_object(
                    'payment_wallet_id', s_wallet_id,
                    'payment_wallet_currency', s_currency,
                    'payment_wallet_identity', s_wallet_identity
                ),
                'payment_method_details', jsonb_build_object(
                    'payment_method_id', s_method_id,
                    'payment_method_checker', s_method,
                    'payment_method_identity', (SELECT translation FROM translate(s_method_identity, p_locale))
                )
            ),
            'payment_profile_receiver_details', jsonb_build_object(
                'users_details', jsonb_build_object(
                    'users_id', r_user_id,
                    'users_names', (
                        SELECT COALESCE(rut.users_names, (SELECT translation FROM translate(r_method_identity, p_locale)))
                        FROM users_table rut
                        WHERE rut.users_id = r_user_id
                    ),
                    'payment_details', receiver_details
                ),
                'payment_wallet_details', jsonb_build_object(
                    'payment_wallet_id', r_wallet_id,
                    'payment_wallet_currency', r_currency,
                    'payment_wallet_identity', r_wallet_identity
                ),
                'payment_method_details', jsonb_build_object(
                    'payment_method_id', r_method_id,
                    'payment_method_checker', r_method,
                    'payment_method_identity', (SELECT translation FROM translate(r_method_identity, p_locale))
                )
            ),
            'sort_created_id', sort_created_id,
            'pools_id', null
        ), transaction_sender_reference, transaction_receiver_reference
        INTO transaction_details, sender_reference, receiver_reference;

        IF transaction_details IS NOT NULL THEN

            IF which_account = 'sender' THEN 
                transfer_currency := s_currency;
                transfer_reference := sender_reference;
                transfer_profile := sender_details;
            ELSIF which_account = 'receiver' THEN
                transfer_currency := r_currency;
                transfer_reference := receiver_reference;
                transfer_profile := receiver_details;
            ELSE 
                transfer_currency := NULL;
                transfer_reference := NULL;
                transfer_profile := NULL;
            END IF;

            IF transfer_profile IS NOT NULL THEN
                result := jsonb_set(result, '{transfer_profile}', to_jsonb(transfer_profile));
            END IF;

            IF transfer_reference IS NOT NULL THEN
                result := jsonb_set(result, '{transfer_reference}', to_jsonb(transfer_reference));
            END IF;

            IF transfer_currency IS NOT NULL THEN
                result := jsonb_set(result, '{transfer_currency}', to_jsonb(transfer_currency));
            END IF;

            result := jsonb_set(result, '{transfer_amount}', to_jsonb(transfer_amount));
            result := jsonb_set(result, '{transfer_type}', to_jsonb(p_type));
            result := jsonb_set(result, '{transfer_time_out}', to_jsonb(transfer_time_out));
            result := jsonb_set(result, '{transfer_method}', to_jsonb(transfer_method));
            result := jsonb_set(result, '{transaction_details}', transaction_details);
            result := jsonb_set(result, '{status}', '"Payment.success"');
        ELSE
            result := jsonb_set(result, '{status}', '"Payment.error"');
        END IF;
    ELSE
        result := jsonb_set(result, '{status}', '"Payment.process_cancelled"');
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'Payment Error: %', SQLERRM;
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM));
        result := jsonb_set(result, '{status}', '"Payment.failed"');
        RETURN result;
END;
$function$;
CREATE OR REPLACE FUNCTION public.get_user_balance(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE 
    p_user_id uuid := auth.uid();
    result JSONB;
BEGIN


    -- Attempt to retrieve the user's balance information
    SELECT jsonb_build_object(
           'users_id', ubt.users_id,
           'users_balance_amount', ubt.users_balance_amount,
           'users_balance_updated_at', ubt.users_balance_updated_at
    ) INTO result 
    FROM personal.users_balance_table ubt
    WHERE ubt.users_id = p_user_id;

    RETURN result;
    
END;
$function$;
CREATE OR REPLACE FUNCTION public._treasury_release_waiting()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c record; n int := 0; v_avail numeric;
BEGIN
  FOR c IN SELECT redeem_code_id, redeem_code_amount, redeem_code_source, users_id, redeem_code_expires FROM redeem_code_table
            WHERE redeem_code_backing = 'waiting' ORDER BY redeem_code_created_at FOR UPDATE LOOP
    SELECT available INTO v_avail FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
    EXIT WHEN v_avail < c.redeem_code_amount;
    PERFORM _treasury_post('mint', c.redeem_code_amount, coalesce(c.redeem_code_source, 'VOUCHER'), c.redeem_code_id, NULL, c.users_id, 'released from waiting');
    UPDATE credit_treasury_table SET waiting = GREATEST(waiting - c.redeem_code_amount, 0) WHERE currency = 'ADC';
    UPDATE redeem_code_table SET redeem_code_backing = 'backed', redeem_code_active = TRUE,
           redeem_code_expires = CASE WHEN redeem_code_expires IS NULL THEN NULL ELSE GREATEST(redeem_code_expires, now() + interval '7 days') END
     WHERE redeem_code_id = c.redeem_code_id;
    n := n + 1;
  END LOOP;
  RETURN n;
END $function$;
CREATE OR REPLACE FUNCTION public._treasury_on_credit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_avail numeric;
BEGIN
  IF NEW.redeem_code_backing IS NOT NULL THEN RETURN NEW; END IF;          -- set by the caller (tests, imports)
  IF NEW.redeem_code_source = 'ENTRY' OR NEW.redeem_code_description = 'USER CODE' THEN
    NEW.redeem_code_backing := 'derived';                                   -- split off a credit already backed
    RETURN NEW;
  END IF;
  IF NEW.redeem_code_source = 'GROUP' THEN                                  -- a host's own money backs it
    PERFORM _treasury_post('fund', NEW.redeem_code_amount, 'host', NEW.redeem_code_id, NULL, NEW.users_id);
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, 'GROUP', NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'host';
    RETURN NEW;
  END IF;
  INSERT INTO credit_treasury_table (currency) VALUES ('ADC') ON CONFLICT (currency) DO NOTHING;
  SELECT available INTO v_avail FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
  IF v_avail >= NEW.redeem_code_amount THEN
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, coalesce(NEW.redeem_code_source, 'VOUCHER'), NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'backed';
  ELSE
    NEW.redeem_code_backing := 'waiting';
    NEW.redeem_code_active := FALSE;                                         -- usable once backed
    UPDATE credit_treasury_table SET waiting = waiting + NEW.redeem_code_amount, updated_at = now() WHERE currency = 'ADC';
  END IF;
  RETURN NEW;
END $function$;
CREATE OR REPLACE FUNCTION public._treasury_on_settle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_share numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'treasury_fee_share')::numeric, 0);
BEGIN
  IF coalesce(NEW.pools_platform_kept, 0) > 0 AND v_share > 0 THEN
    PERFORM _treasury_post('fund', round(NEW.pools_platform_kept * v_share, 2), 'fees', NULL, NEW.pools_id);
    PERFORM _treasury_release_waiting();
  END IF;
  RETURN NULL;
END $function$;
CREATE OR REPLACE FUNCTION public._treasury_expire()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE u uuid; l record; v_backing text; n int := 0;
BEGIN
  FOR u IN SELECT DISTINCT users_id FROM redeem_code_table
            WHERE redeem_code_closed_at IS NULL AND redeem_code_backing IN ('backed', 'host', 'legacy')
              AND (redeem_code_expires < now() OR NOT redeem_code_active) LOOP
    FOR l IN SELECT * FROM _play_credit_lots(u) WHERE NOT live LOOP
      SELECT redeem_code_backing INTO v_backing FROM redeem_code_table
       WHERE redeem_code_id = l.code_id AND redeem_code_closed_at IS NULL AND redeem_code_backing IN ('backed', 'host', 'legacy');
      CONTINUE WHEN v_backing IS NULL;
      -- still paying an entry that has not settled: leave it for tomorrow
      CONTINUE WHEN EXISTS (SELECT 1 FROM play_credit_hold_table h JOIN redeemable_table r ON r.redeem_code_id = h.entry_code_id
                             WHERE h.source_code_id = l.code_id AND h.returned_at IS NULL AND r.redeemable_status = 'RedeemableStatus.pending');
      IF l.remaining > 0 THEN
        PERFORM _treasury_post(CASE WHEN v_backing = 'legacy' THEN 'void' ELSE 'expire' END, l.remaining, v_backing, l.code_id, NULL, u);
      END IF;
      UPDATE redeem_code_table SET redeem_code_closed_at = now() WHERE redeem_code_id = l.code_id;
      n := n + 1;
    END LOOP;
  END LOOP;
  PERFORM _treasury_release_waiting();
  RETURN n;
END $function$;
CREATE OR REPLACE FUNCTION public.treasury_fund(p_amount numeric, p_source text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_released int;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  IF p_source NOT IN ('advert', 'sponsor', 'owner') OR coalesce(p_amount, 0) <= 0 THEN RETURN jsonb_build_object('status', 'Treasury.bad_request'); END IF;
  PERFORM _treasury_post('fund', p_amount, p_source, NULL, NULL, auth.uid(), p_note);
  v_released := _treasury_release_waiting();
  RETURN jsonb_build_object('status', 'Treasury.ok', 'released', v_released) || (SELECT to_jsonb(t) - 'currency' FROM credit_treasury_table t WHERE currency = 'ADC');
END $function$;
CREATE OR REPLACE FUNCTION public.treasury_overview(p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Treasury.ok',
    'balances', coalesce((SELECT to_jsonb(t) - 'currency' FROM credit_treasury_table t WHERE currency = 'ADC'), '{}'::jsonb),
    'flows', coalesce((SELECT jsonb_agg(x) FROM (SELECT kind, coalesce(source, '') AS source, sum(amount) AS amount, count(*) AS entries
                         FROM credit_treasury_ledger_table WHERE created_at > now() - make_interval(days => LEAST(GREATEST(coalesce(p_days, 30), 1), 365))
                         GROUP BY 1, 2 ORDER BY 1, 3 DESC) x), '[]'::jsonb),
    'recent', coalesce((SELECT jsonb_agg(y) FROM (SELECT created_at, kind, source, amount, note, available_after, outstanding_after
                          FROM credit_treasury_ledger_table ORDER BY created_at DESC LIMIT 50) y), '[]'::jsonb));
END $function$;

REVOKE ALL ON FUNCTION public._treasury_release_waiting() FROM PUBLIC, anon, authenticated;
DROP FUNCTION IF EXISTS public._credit_seat_open_trg(); DROP FUNCTION IF EXISTS public._credit_seat_refund_trg(); DROP FUNCTION IF EXISTS public._credit_seat_settle_trg();
DROP FUNCTION IF EXISTS public._credit_seat_settle(uuid, uuid, uuid, numeric, numeric); DROP FUNCTION IF EXISTS public._credit_pot_share(uuid);
DROP FUNCTION IF EXISTS public._credit_seat_refund(uuid); DROP FUNCTION IF EXISTS public._credit_seat_open(uuid, uuid, numeric);
DROP FUNCTION IF EXISTS public._credit_lock_move(uuid, numeric, text, uuid, uuid, text); DROP FUNCTION IF EXISTS public._credit_locked(uuid);
DROP FUNCTION IF EXISTS public._credit_unlock_ratio(); DROP FUNCTION IF EXISTS public._credit_budget_left(); DROP FUNCTION IF EXISTS public.credit_budget_today();
DROP TABLE IF EXISTS public.credit_seat_table; DROP TABLE IF EXISTS public.credit_lock_ledger_table; DROP TABLE IF EXISTS public.credit_lock_table;
DELETE FROM public.platform_config_table WHERE config_key IN ('credit_budget_share', 'credit_daily_floor', 'credit_unlock_ratio');
COMMIT;
