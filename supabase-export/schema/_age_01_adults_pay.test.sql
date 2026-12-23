BEGIN;
CREATE OR REPLACE FUNCTION public.charge_user_quiz_pool(p_user_id uuid, p_challenge_id uuid, p_locale text, p_country text, p_gender text, p_age text, p_redeem_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    result              JSONB := '{"status": null, "error": null, "redeemable_id": null,
                                   "transaction_details": null, "redeem_code_id": null, "called": "117"}';
    quiz_amount         INT;
    code_amount         INT;
    pay_amount          INT;
    sender_profile      JSONB;
    receiver_profile    JSONB;
    redeem_id           UUID;
    redeem_rule_id      UUID;
    redeemed_id         UUID;       -- existing redeemable row for this user+code
    transaction_details JSONB;
    p_redeemable_id     UUID;
    user_redeem_id      UUID;
    v_entry_id          UUID;       -- _wallet_01: the entry code made from play credit in this call
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
 
    RAISE LOG 'charge_user_quiz_pool called - user: %, challenge: %, has_redeem_code: %',
              p_user_id, p_challenge_id, p_redeem_code;
 
    -- ── [1] Fetch challenge price ─────────────────────────────────────────────
    SELECT ct.challenge_price
    INTO quiz_amount
    FROM challenge_table ct
    WHERE ct.challenge_id = p_challenge_id;
 
    IF quiz_amount IS NULL THEN
        result := jsonb_set(result, '{status}', '"Payment.invalid_challenge"');
        result := jsonb_set(result, '{error}',  '"Challenge not found or invalid price"');
        RETURN result;
    END IF;
 
    IF quiz_amount < 0 THEN
        result := jsonb_set(result, '{status}', '"Payment.invalid_price"');
        result := jsonb_set(result, '{error}',  '"Challenge price cannot be negative"');
        RETURN result;
    END IF;

    -- _age_01 (D8): a paid entry is for adults, read from the date of birth on the server.
    IF quiz_amount > 0 AND NOT public._share_is_adult(p_user_id) THEN
        result := jsonb_set(result, '{status}', '"Payment.adults_only"');
        result := jsonb_set(result, '{error}',  '"Paid entries are for 18 and over"');
        RETURN result;
    END IF;
 
    -- ── [2] Redeem code logic ─────────────────────────────────────────────────
    -- _wallet_01: no code chosen and the switch on: play credit pays what it can, as one entry code.
    IF p_redeem_code IS NULL AND quiz_amount > 0
       AND COALESCE((SELECT auto_use FROM play_credit_setting_table WHERE users_id = p_user_id), TRUE) THEN
        SELECT e.code_id, e.code_value INTO v_entry_id, p_redeem_code FROM _play_credit_entry_code(p_user_id, quiz_amount) e;
    END IF;

    IF p_redeem_code IS NOT NULL THEN
 
        -- Code must belong to this exact user (users_id NOT NULL now).
        SELECT rct.redeem_code_amount, rct.redeem_code_id, rct.redeem_code_rule_id
        INTO code_amount, redeem_id, redeem_rule_id
        FROM redeem_code_table rct
        WHERE rct.redeem_code_value  = p_redeem_code
          AND rct.users_id           = p_user_id          -- strict ownership
          AND rct.redeem_code_active = TRUE
          -- _wallet_01: an entry code only in the call that made it; a credit partly in use is not a whole code
          AND (rct.redeem_code_source IS DISTINCT FROM 'ENTRY' OR rct.redeem_code_id = v_entry_id)
          AND NOT EXISTS (SELECT 1 FROM play_credit_hold_table h
                          WHERE h.source_code_id = rct.redeem_code_id AND h.returned_at IS NULL
                            AND EXISTS (SELECT 1 FROM redeemable_table r WHERE r.redeem_code_id = h.entry_code_id))
          AND (rct.redeem_code_expires IS NULL OR rct.redeem_code_expires > NOW())
        FOR UPDATE;
 
        IF redeem_id IS NOT NULL THEN
 
            -- Single-use guard: if a successful redeemable row already exists, block.
            SELECT rt.redeemable_id
            INTO redeemed_id
            FROM redeemable_table rt
            WHERE rt.redeem_code_id = redeem_id
              AND rt.users_id       = p_user_id
            LIMIT 1;
 
            IF redeemed_id IS NOT NULL THEN
                -- Code already used — pay full price without discount.
                pay_amount := quiz_amount;
                redeem_id  := NULL;     -- treat as if no code was supplied
            ELSE
                pay_amount := quiz_amount - code_amount;
            END IF;
        ELSE
            -- Code not found or not owned by this user.
            pay_amount := quiz_amount;
        END IF;
    ELSE
        pay_amount := quiz_amount;
    END IF;
 
    -- ── [3] Payment ───────────────────────────────────────────────────────────
    IF pay_amount > 0 THEN
 
        SELECT * INTO sender_profile
        FROM create_or_get_academix_profile(p_user_id);
 
        IF sender_profile IS NULL THEN
            result := jsonb_set(result, '{status}', '"Payment.profile_error"');
            result := jsonb_set(result, '{error}',  '"Failed to create or retrieve sender profile"');
            RETURN result;
        END IF;
 
        SELECT * INTO receiver_profile
        FROM create_or_get_wallet_profile(p_user_id, p_locale, p_country, p_gender, p_age);
 
        IF receiver_profile IS NULL THEN
            result := jsonb_set(result, '{status}', '"Payment.profile_error"');
            result := jsonb_set(result, '{error}',  '"Failed to create or retrieve receiver profile"');
            RETURN result;
        END IF;
 
        SELECT * FROM handle_user_payment(
            p_user_id,
            (sender_profile  ->>'payment_profile_id')::UUID,
            (receiver_profile->>'payment_profile_id')::UUID,
            pay_amount,
            'TransactionType.quiz',
            p_locale, p_country, p_gender, p_age,
            ''
        ) INTO transaction_details;
 
        IF transaction_details IS NULL THEN
            result := jsonb_set(result, '{status}', '"Payment.handler_error"');
            result := jsonb_set(result, '{error}',  '"Payment handler returned null response"');
            RETURN result;
        END IF;
 
        IF (transaction_details->'transaction_details'->>'transaction_id')::UUID IS NOT NULL
           AND (transaction_details->>'status') = 'Payment.success' THEN
 
            -- Mark the redeem code as used (only if it was valid and owned)
            IF redeem_id IS NOT NULL THEN
                INSERT INTO redeemable_table (redeem_code_id, users_id, redeemable_status)
                VALUES (redeem_id, p_user_id, 'RedeemableStatus.pending')
                RETURNING redeemable_id INTO p_redeemable_id;
 
                result := jsonb_set(result, '{redeemable_id}', to_jsonb(p_redeemable_id));
            END IF;
 
            result := jsonb_set(result, '{transaction_details}',
                (transaction_details->'transaction_details')::JSONB);
 
            IF transaction_details->>'status' IS NOT NULL THEN
                result := jsonb_set(result, '{status}',
                    to_jsonb(transaction_details->>'status'));
            END IF;
 
        ELSE
            IF transaction_details->>'status' IS NOT NULL THEN
                result := jsonb_set(result, '{status}',
                    to_jsonb(transaction_details->>'status'));
            END IF;
            IF transaction_details->>'error' IS NOT NULL THEN
                result := jsonb_set(result, '{error}',
                    to_jsonb(transaction_details->>'error'));
            END IF;
            IF transaction_details->>'called' IS NOT NULL THEN
                result := jsonb_set(result, '{called}',
                    to_jsonb(transaction_details->>'called'));
            END IF;
        END IF;
 
    ELSIF pay_amount <= 0 THEN
        -- Free or fully covered by redeem code
        IF redeem_id IS NOT NULL THEN
            -- _quiz_02: the change from a code worth more than the entry is issued when the entry is
            -- taken (complete_pool_users_charge), not here. Issued at join, it was kept when the player
            -- left or the pool did not fill, while the code itself became usable again: join, leave,
            -- repeat, and the change codes piled up for nothing.
 
            INSERT INTO redeemable_table (redeem_code_id, users_id, redeemable_status)
            VALUES (redeem_id, p_user_id, 'RedeemableStatus.pending')
            RETURNING redeemable_id INTO p_redeemable_id;
 
            IF user_redeem_id IS NOT NULL THEN
                result := jsonb_set(result, '{redeem_code_id}', to_jsonb(user_redeem_id));
            END IF;
 
            result := jsonb_set(result, '{redeemable_id}', to_jsonb(p_redeemable_id));
        END IF;
 
        result := jsonb_set(result, '{status}', '"Payment.success"');
    END IF;

    -- _wallet_01: an entry code whose payment did not go through is never used.
    IF v_entry_id IS NOT NULL AND COALESCE(result->>'status', '') <> 'Payment.success' THEN
        UPDATE redeem_code_table SET redeem_code_active = FALSE WHERE redeem_code_id = v_entry_id;
    END IF;

    RETURN result;
 
EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}',  to_jsonb(SQLERRM));
        result := jsonb_set(result, '{status}', '"Payment.failed"');
        IF result IS NULL THEN
            result := jsonb_build_object('status', 'Payment.failed', 'error', SQLERRM);
        END IF;
        RETURN result;
END;
$function$;

UPDATE features_table f
   SET age_control = (SELECT jsonb_object_agg(l.loc, (SELECT jsonb_object_agg(e.k, CASE WHEN e.k ~ '^[0-9]+$' AND e.k::int < 18
                                                                                       THEN e.v || '{"value": false}'::jsonb ELSE e.v END)
                                                       FROM jsonb_each(l.lv) AS e(k, v)))
                      FROM jsonb_each(f.age_control) AS l(loc, lv))
 WHERE f.features_checker IN ('Features.top_up', 'Features.withdraw', 'Features.academix_quiz_payment');

DO $t$ DECLARE v_minor uuid; v_adult uuid; v_ch uuid; r jsonb; st text;
BEGIN
  SELECT challenge_id INTO v_ch FROM challenge_table WHERE challenge_price > 0 LIMIT 1;
  SELECT users_id INTO v_minor FROM users_table LIMIT 1;
  UPDATE users_table SET users_dob = to_char(current_date - interval '15 years', 'YYYY-MM-DD') WHERE users_id = v_minor;
  r := charge_user_quiz_pool(v_minor, v_ch, 'en', 'NG', 'Gender.female', '15', NULL);
  IF r->>'status' <> 'Payment.adults_only' THEN RAISE EXCEPTION 'TEST minor charged: %', r; END IF;
  UPDATE users_table SET users_dob = to_char(current_date - interval '18 years' - interval '1 day', 'YYYY-MM-DD') WHERE users_id = v_minor;
  r := charge_user_quiz_pool(v_minor, v_ch, 'en', 'NG', 'Gender.female', '18', NULL);
  IF r->>'status' = 'Payment.adults_only' THEN RAISE EXCEPTION 'TEST adult refused: %', r; END IF;
  st := r->>'status';
  PERFORM set_config('request.jwt.claims', '{"role": "service_role"}', true);
  IF (get_feature_status('Features.top_up', 'en', NULL, '15', 'ng') ->> 'features_active')::boolean THEN RAISE EXCEPTION 'TEST top-up open at 15'; END IF;
  IF (get_feature_status('Features.withdraw', 'fr', NULL, '17', 'ng') ->> 'features_active')::boolean THEN RAISE EXCEPTION 'TEST withdraw open at 17 (fr)'; END IF;
  IF NOT (get_feature_status('Features.top_up', 'en', NULL, '18', 'ng') ->> 'features_active')::boolean THEN RAISE EXCEPTION 'TEST top-up closed at 18'; END IF;
  IF NOT (get_feature_status('Features.quiz_taking', 'en', NULL, '12', 'ng') ->> 'features_active')::boolean THEN RAISE EXCEPTION 'TEST free play closed at 12'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK adult status: %', st;
END $t$;
ROLLBACK;
