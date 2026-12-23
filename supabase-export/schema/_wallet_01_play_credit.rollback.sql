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
 
    -- ── [2] Redeem code logic ─────────────────────────────────────────────────
    IF p_redeem_code IS NOT NULL THEN
 
        -- Code must belong to this exact user (users_id NOT NULL now).
        SELECT rct.redeem_code_amount, rct.redeem_code_id, rct.redeem_code_rule_id
        INTO code_amount, redeem_id, redeem_rule_id
        FROM redeem_code_table rct
        WHERE rct.redeem_code_value  = p_redeem_code
          AND rct.users_id           = p_user_id          -- strict ownership
          AND rct.redeem_code_active = TRUE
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

CREATE OR REPLACE FUNCTION public.get_users_redeem_code(p_locale text, p_limit_by integer, p_after_codes jsonb, p_search_key text DEFAULT NULL::text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
  sortID TEXT;
  direction TEXT;
BEGIN



  sortID := (p_after_codes->>'sort_id')::TEXT;
  direction := (p_after_codes->>'direction')::TEXT;

    RETURN QUERY 
    SELECT 
        jsonb_build_object(
            'redeem_code_amount', rct.redeem_code_amount, -- Amount associated with the code
            'redeem_code_id', rct.redeem_code_id,          -- Unique ID of the redeem code
            'redeem_code_value', rct.redeem_code_value,
            'redeem_rule_top', COALESCE(rcrt.redeem_code_rule_top, FALSE),
            'redeem_rule_mid', COALESCE(rcrt.redeem_code_rule_mid, FALSE),
            'redeem_rule_bot', COALESCE(rcrt.redeem_code_rule_bot, FALSE),
            'redeem_rule_rank1', COALESCE(rcrt.redeem_code_rule_rank1, FALSE),
            'redeem_rule_rank2', COALESCE(rcrt.redeem_code_rule_rank2, FALSE),
            'redeem_rule_rank3', COALESCE(rcrt.redeem_code_rule_rank3, FALSE),
            'redeem_code_expires', rct.redeem_code_expires,
            'sort_created_id', rct.sort_created_id
        )
    FROM redeem_code_table rct
    LEFT JOIN redeem_code_rule_table rcrt ON rcrt.redeem_code_rule_id = rct.redeem_code_rule_id
    WHERE (rct.users_id IS NULL OR rct.users_id = p_user_id) -- Code is either for all users or specific to the user
      AND rct.redeem_code_active = TRUE                   -- Code is active
      AND NOT EXISTS (
          SELECT 1 
          FROM redeemable_table rt 
          WHERE rt.redeem_code_id = rct.redeem_code_id 
            AND rt.users_id = p_user_id
      )
      AND (rct.redeem_code_expires IS NULL OR rct.redeem_code_expires > NOW())
      AND (p_search_key IS NULL OR p_search_key = '' OR
           rct.redeem_code_value ILIKE '%' || p_search_key || '%' OR
           rct.redeem_code_amount::text ILIKE '%' || p_search_key || '%')
      AND (
        sortID IS NULL OR (
          (direction = 'oldest' AND (rct.sort_created_id)::TEXT < sortID)
          OR (direction = 'latest' AND (rct.sort_created_id)::TEXT > sortID)
        )
      )
    ORDER BY
      CASE
        WHEN direction = 'oldest' OR direction IS NULL THEN rct.sort_created_id
      END DESC,
      CASE
        WHEN direction = 'latest' THEN rct.sort_created_id
      END ASC
    LIMIT p_limit_by;
END;
$function$;

DROP TRIGGER IF EXISTS play_credit_release ON public.redeemable_table;
DROP FUNCTION IF EXISTS public.play_credit_set_auto(boolean);
DROP FUNCTION IF EXISTS public.play_credit_summary(text);
DROP FUNCTION IF EXISTS public._play_credit_entry_code(uuid, numeric);
DROP FUNCTION IF EXISTS public._play_credit_lots(uuid);
DROP FUNCTION IF EXISTS public._play_credit_release();
-- The hold and setting tables stay (holds record credit in use by entries already made). With the
-- functions gone, entry codes still settle and release as ordinary codes.
COMMIT;
