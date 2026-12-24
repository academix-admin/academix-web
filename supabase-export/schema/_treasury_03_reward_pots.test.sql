BEGIN;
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

-- 1. The unlock rule goes (no player's money was ever locked: its tables are empty).
DROP TRIGGER IF EXISTS credit_seat_open ON public.transaction_table;
DROP TRIGGER IF EXISTS credit_seat_refund ON public.transaction_table;
DROP TRIGGER IF EXISTS credit_seat_settle ON public.pools_members_table;
DROP FUNCTION IF EXISTS public._credit_seat_open_trg(); DROP FUNCTION IF EXISTS public._credit_seat_refund_trg(); DROP FUNCTION IF EXISTS public._credit_seat_settle_trg();
DROP FUNCTION IF EXISTS public._credit_seat_settle(uuid, uuid, uuid, numeric, numeric); DROP FUNCTION IF EXISTS public._credit_pot_share(uuid);
DROP FUNCTION IF EXISTS public._credit_seat_refund(uuid); DROP FUNCTION IF EXISTS public._credit_seat_open(uuid, uuid, numeric);
DROP FUNCTION IF EXISTS public._credit_lock_move(uuid, numeric, text, uuid, uuid, text);
DO $d$ BEGIN
  IF EXISTS (SELECT 1 FROM public.credit_lock_ledger_table) OR EXISTS (SELECT 1 FROM public.credit_seat_table) THEN
    RAISE EXCEPTION 'unlock records exist; stop';
  END IF;
END $d$;
DROP TABLE IF EXISTS public.credit_seat_table; DROP TABLE IF EXISTS public.credit_lock_ledger_table; DROP TABLE IF EXISTS public.credit_lock_table;
DELETE FROM public.platform_config_table WHERE config_key IN ('credit_budget_share', 'credit_daily_floor', 'credit_unlock_ratio');

-- 2. Reward pots.
INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('income_map', '{"rewards":0.20,"salaries":0.20,"servers":0.12,"operations":0.10,"tax":0.10,"reserve":0.10,"ceo":0.10,"growth":0.08}',
   'How every naira Academix keeps (games, advert cut) is split into envelopes; rewards fills the play credit pots (_treasury_03). Shares add up to 1.'),
  ('credit_pot_split', '{"streak":0.20,"mission":0.30,"achievement":0.30,"level":0.08,"invite":0.06,"report":0.03,"promo":0.03}',
   'How the rewards envelope is split between the reward pots (_treasury_03). Shares add up to 1.'),
  ('credit_advert_cut', '0.40', 'Academix''s cut of an advertiser''s money; the rest fills the advert pot for viewers (_treasury_03).')
ON CONFLICT (config_key) DO NOTHING;
CREATE TABLE IF NOT EXISTS public.credit_pot_table (
  pot text PRIMARY KEY,
  balance numeric NOT NULL DEFAULT 0 CHECK (balance >= 0),
  funded_total numeric NOT NULL DEFAULT 0,
  given_total numeric NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.credit_pot_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.credit_pot_table FROM anon, authenticated;
ALTER TABLE public.credit_treasury_ledger_table ADD COLUMN IF NOT EXISTS pot text;

-- Income envelopes: a running balance per job, with an append-only record (the money itself stays in the bank and Flutterwave).
CREATE TABLE IF NOT EXISTS public.income_envelope_table (
  envelope text PRIMARY KEY,
  balance numeric NOT NULL DEFAULT 0,
  received_total numeric NOT NULL DEFAULT 0,
  spent_total numeric NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.income_ledger_table (
  entry_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_at timestamptz NOT NULL DEFAULT now(),
  kind text NOT NULL CHECK (kind IN ('income', 'spend')),
  envelope text NOT NULL,
  amount numeric NOT NULL CHECK (amount > 0),
  source text, pools_id uuid, users_id uuid, note text,
  balance_after numeric NOT NULL
);
CREATE INDEX IF NOT EXISTS income_ledger_time ON public.income_ledger_table (created_at DESC);
DROP TRIGGER IF EXISTS income_ledger_append_only ON public.income_ledger_table;
CREATE TRIGGER income_ledger_append_only BEFORE UPDATE OR DELETE ON public.income_ledger_table
  FOR EACH ROW EXECUTE FUNCTION public._treasury_ledger_append_only();
ALTER TABLE public.income_envelope_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.income_ledger_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.income_envelope_table, public.income_ledger_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._income_post(p_kind text, p_envelope text, p_amount numeric, p_source text DEFAULT NULL,
    p_pool uuid DEFAULT NULL, p_user uuid DEFAULT NULL, p_note text DEFAULT NULL)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_bal numeric;
BEGIN
  IF coalesce(p_amount, 0) <= 0 THEN RETURN NULL; END IF;
  INSERT INTO income_envelope_table (envelope) VALUES (p_envelope) ON CONFLICT (envelope) DO NOTHING;
  UPDATE income_envelope_table
     SET balance = balance + CASE WHEN p_kind = 'income' THEN p_amount ELSE -p_amount END,
         received_total = received_total + CASE WHEN p_kind = 'income' THEN p_amount ELSE 0 END,
         spent_total = spent_total + CASE WHEN p_kind = 'spend' THEN p_amount ELSE 0 END,
         updated_at = now()
   WHERE envelope = p_envelope RETURNING balance INTO v_bal;
  INSERT INTO income_ledger_table (kind, envelope, amount, source, pools_id, users_id, note, balance_after)
  VALUES (p_kind, p_envelope, p_amount, p_source, p_pool, p_user, p_note, v_bal);
  RETURN v_bal;
END $f$;

-- Which pot pays a credit, from where it came.
CREATE OR REPLACE FUNCTION public._credit_pot_of(p_source text, p_description text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$
  SELECT CASE upper(coalesce(p_source, ''))
    WHEN 'STREAK' THEN 'streak' WHEN 'MISSION' THEN 'mission' WHEN 'ACHIEVEMENT' THEN 'achievement'
    WHEN 'LEVEL' THEN 'level' WHEN 'REFERRAL' THEN 'invite' WHEN 'REPORT' THEN 'report'
    WHEN 'ADVERT' THEN 'advert' WHEN 'HUNT' THEN 'hunt' ELSE 'promo' END
$f$;
CREATE OR REPLACE FUNCTION public._credit_pot_left(p_pot text) RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT coalesce((SELECT balance FROM credit_pot_table WHERE pot = p_pot), 0)
$f$;

-- One movement: totals, the pot, and the ledger row together.
DROP FUNCTION IF EXISTS public._treasury_post(text, numeric, text, uuid, uuid, uuid, text);
CREATE OR REPLACE FUNCTION public._treasury_post(p_kind text, p_amount numeric, p_source text DEFAULT NULL, p_code uuid DEFAULT NULL,
    p_pool uuid DEFAULT NULL, p_user uuid DEFAULT NULL, p_note text DEFAULT NULL, p_pot text DEFAULT NULL)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE t credit_treasury_table;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN; END IF;
  INSERT INTO credit_treasury_table (currency) VALUES ('ADC') ON CONFLICT (currency) DO NOTHING;
  SELECT * INTO t FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
  CASE p_kind
    WHEN 'fund'   THEN t.available := t.available + p_amount;
    WHEN 'mint'   THEN t.available := t.available - p_amount; t.outstanding := t.outstanding + p_amount;
    WHEN 'spend'  THEN t.outstanding := t.outstanding - p_amount;
    WHEN 'expire' THEN t.outstanding := t.outstanding - p_amount; t.available := t.available + p_amount;
    WHEN 'void'   THEN t.outstanding := t.outstanding - p_amount;
  END CASE;
  UPDATE credit_treasury_table SET available = t.available, outstanding = GREATEST(t.outstanding, 0), updated_at = now() WHERE currency = 'ADC';
  IF p_pot IS NOT NULL AND p_kind IN ('fund', 'mint', 'expire') THEN
    INSERT INTO credit_pot_table (pot) VALUES (p_pot) ON CONFLICT (pot) DO NOTHING;
    UPDATE credit_pot_table
       SET balance = balance + CASE WHEN p_kind = 'mint' THEN -p_amount ELSE p_amount END,
           funded_total = funded_total + CASE WHEN p_kind = 'fund' THEN p_amount ELSE 0 END,
           given_total = given_total + CASE WHEN p_kind = 'mint' THEN p_amount WHEN p_kind = 'expire' THEN -p_amount ELSE 0 END,
           updated_at = now()
     WHERE pot = p_pot;
  END IF;
  INSERT INTO credit_treasury_ledger_table (kind, source, amount, redeem_code_id, pools_id, users_id, note, available_after, outstanding_after, pot)
  VALUES (p_kind, p_source, p_amount, p_code, p_pool, p_user, p_note, t.available, GREATEST(t.outstanding, 0), p_pot);
END $f$;

-- Money Academix keeps: split by the income map into envelopes; the rewards envelope fills the pots by their split.
-- Returns what went to the pots.
CREATE OR REPLACE FUNCTION public._treasury_fill(p_income numeric, p_source text, p_pool uuid DEFAULT NULL, p_note text DEFAULT NULL)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_map jsonb := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'income_map')::jsonb, '{}'::jsonb);
        v_split jsonb := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_pot_split')::jsonb, '{}'::jsonb);
        e text; ev text; k text; v text; v_env numeric; v_part numeric; v_total numeric := 0;
BEGIN
  IF coalesce(p_income, 0) <= 0 THEN RETURN 0; END IF;
  FOR e, ev IN SELECT * FROM jsonb_each_text(v_map) LOOP
    v_env := round(p_income * ev::numeric, 2);
    CONTINUE WHEN v_env <= 0;
    PERFORM _income_post('income', e, v_env, p_source, p_pool, NULL, p_note);
    IF e = 'rewards' THEN
      FOR k, v IN SELECT * FROM jsonb_each_text(v_split) LOOP
        v_part := round(v_env * v::numeric, 2);
        IF v_part > 0 THEN
          PERFORM _treasury_post('fund', v_part, p_source, NULL, p_pool, NULL, p_note, k);
          v_total := v_total + v_part;
        END IF;
      END LOOP;
      PERFORM _income_post('spend', e, v_total, p_source, p_pool, NULL, 'to the play credit pots');
    END IF;
  END LOOP;
  RETURN v_total;
END $f$;

-- Administrators: a payment out of an envelope (servers, salaries, your pay...), recorded with its note.
CREATE OR REPLACE FUNCTION public.income_spend(p_envelope text, p_amount numeric, p_note text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Income.not_allowed'); END IF;
  IF p_envelope IS NULL OR p_envelope = 'rewards' OR coalesce(p_amount, 0) <= 0 OR coalesce(trim(p_note), '') = ''
     OR NOT ((SELECT config_value FROM platform_config_table WHERE config_key = 'income_map')::jsonb ? p_envelope) THEN
    RETURN jsonb_build_object('status', 'Income.bad_request');
  END IF;
  RETURN jsonb_build_object('status', 'Income.ok', 'balance', _income_post('spend', p_envelope, p_amount, 'spend', NULL, auth.uid(), trim(p_note)));
END $f$;

-- Every credit is paid from its pot; an empty pot refuses it (callers turn that into "paused").
CREATE OR REPLACE FUNCTION public._treasury_on_credit() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_pot text; v_left numeric;
BEGIN
  IF NEW.redeem_code_backing IS NOT NULL THEN RETURN NEW; END IF;          -- set by the caller (tests, imports)
  IF NEW.redeem_code_source = 'ENTRY' OR NEW.redeem_code_description = 'USER CODE' THEN
    NEW.redeem_code_backing := 'derived';                                   -- split off a credit already given
    RETURN NEW;
  END IF;
  IF NEW.redeem_code_source = 'GROUP' THEN                                  -- a host's own money pays it
    PERFORM _treasury_post('fund', NEW.redeem_code_amount, 'host', NEW.redeem_code_id, NULL, NEW.users_id);
    PERFORM _treasury_post('mint', NEW.redeem_code_amount, 'GROUP', NEW.redeem_code_id, NULL, NEW.users_id);
    NEW.redeem_code_backing := 'host';
    RETURN NEW;
  END IF;
  v_pot := _credit_pot_of(NEW.redeem_code_source, NEW.redeem_code_description);
  INSERT INTO credit_pot_table (pot) VALUES (v_pot) ON CONFLICT (pot) DO NOTHING;
  SELECT balance INTO v_left FROM credit_pot_table WHERE pot = v_pot FOR UPDATE;
  IF v_left < NEW.redeem_code_amount THEN
    RAISE EXCEPTION 'Credit.pot_empty' USING DETAIL = v_pot;
  END IF;
  PERFORM _treasury_post('mint', NEW.redeem_code_amount, coalesce(NEW.redeem_code_source, 'VOUCHER'), NEW.redeem_code_id, NULL, NEW.users_id, NULL, v_pot);
  NEW.redeem_code_backing := 'backed';
  RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION public._treasury_on_settle() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  PERFORM _treasury_fill(NEW.pools_platform_kept, 'fees', NEW.pools_id);
  RETURN NULL;
END $f$;

-- Daily: the unused part of an expired credit goes back to its pot (void for pre-treasury credits); spent-out credits close.
CREATE OR REPLACE FUNCTION public._treasury_expire() RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE u uuid; l record; c record; n int := 0;
BEGIN
  FOR u IN SELECT DISTINCT users_id FROM redeem_code_table
            WHERE redeem_code_closed_at IS NULL AND redeem_code_backing IN ('backed', 'host', 'legacy')
              AND (redeem_code_expires < now() OR NOT redeem_code_active) LOOP
    FOR l IN SELECT * FROM _play_credit_lots(u) WHERE NOT live LOOP
      SELECT redeem_code_backing AS backing, redeem_code_source AS source, redeem_code_description AS description INTO c FROM redeem_code_table
       WHERE redeem_code_id = l.code_id AND redeem_code_closed_at IS NULL AND redeem_code_backing IN ('backed', 'host', 'legacy');
      CONTINUE WHEN c.backing IS NULL;
      CONTINUE WHEN EXISTS (SELECT 1 FROM play_credit_hold_table h JOIN redeemable_table r ON r.redeem_code_id = h.entry_code_id
                             WHERE h.source_code_id = l.code_id AND h.returned_at IS NULL AND r.redeemable_status = 'RedeemableStatus.pending');
      IF l.remaining > 0 THEN
        PERFORM _treasury_post(CASE WHEN c.backing = 'legacy' THEN 'void' ELSE 'expire' END, l.remaining, c.backing, l.code_id, NULL, u, NULL,
                               CASE WHEN c.backing = 'backed' THEN _credit_pot_of(c.source, c.description) END);
      END IF;
      UPDATE redeem_code_table SET redeem_code_closed_at = now() WHERE redeem_code_id = l.code_id;
      n := n + 1;
    END LOOP;
  END LOOP;
  RETURN n;
END $f$;

DROP FUNCTION IF EXISTS public._credit_budget_left(); DROP FUNCTION IF EXISTS public.credit_budget_today();

-- Administrators: money in, and the overview.
--   advert: the advertiser's money; Academix's cut is income (its reward share fills the pots), the rest fills the advert pot
--   sponsor / owner: into one pot (p_pot, e.g. 'hunt' before a hunt, 'promo' for welcome credit), or split like the fees
DROP FUNCTION IF EXISTS public.treasury_fund(numeric, text, text);
CREATE OR REPLACE FUNCTION public.treasury_fund(p_amount numeric, p_source text, p_note text DEFAULT NULL, p_pot text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_cut numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_advert_cut')::numeric, 0.40);
        v_split jsonb := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_pot_split')::jsonb, '{}'::jsonb);
        k text; v text;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  IF p_source NOT IN ('advert', 'sponsor', 'owner') OR coalesce(p_amount, 0) <= 0
     OR (p_pot IS NOT NULL AND p_pot NOT IN ('streak', 'mission', 'achievement', 'level', 'invite', 'report', 'promo', 'advert', 'hunt')) THEN
    RETURN jsonb_build_object('status', 'Treasury.bad_request');
  END IF;
  IF p_source = 'advert' THEN
    PERFORM _treasury_post('fund', round(p_amount * (1 - v_cut), 2), 'advert', NULL, NULL, auth.uid(), p_note, 'advert');
    PERFORM _treasury_fill(round(p_amount * v_cut, 2), 'advert cut', NULL, p_note);
  ELSIF p_pot IS NOT NULL THEN
    PERFORM _treasury_post('fund', p_amount, p_source, NULL, NULL, auth.uid(), p_note, p_pot);
  ELSE
    FOR k, v IN SELECT * FROM jsonb_each_text(v_split) LOOP
      PERFORM _treasury_post('fund', round(p_amount * v::numeric, 2), p_source, NULL, NULL, auth.uid(), p_note, k);
    END LOOP;
  END IF;
  RETURN jsonb_build_object('status', 'Treasury.ok', 'pots', (SELECT jsonb_object_agg(pot, balance) FROM credit_pot_table));
END $f$;

CREATE OR REPLACE FUNCTION public.treasury_overview(p_days int DEFAULT 30)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Treasury.ok',
    'pots', coalesce((SELECT jsonb_agg(jsonb_build_object('pot', pot, 'balance', balance, 'funded', funded_total, 'given', given_total) ORDER BY pot) FROM credit_pot_table), '[]'::jsonb),
    'split', (SELECT config_value::jsonb FROM platform_config_table WHERE config_key = 'credit_pot_split'),
    'income_map', (SELECT config_value::jsonb FROM platform_config_table WHERE config_key = 'income_map'),
    'envelopes', coalesce((SELECT jsonb_agg(jsonb_build_object('envelope', envelope, 'balance', balance, 'received', received_total, 'spent', spent_total) ORDER BY envelope) FROM income_envelope_table), '[]'::jsonb),
    'income_recent', coalesce((SELECT jsonb_agg(z) FROM (SELECT created_at, kind, envelope, amount, source, note FROM income_ledger_table ORDER BY created_at DESC LIMIT 50) z), '[]'::jsonb),
    'advert_cut', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'credit_advert_cut'),
    'balances', coalesce((SELECT to_jsonb(t) - 'currency' - 'waiting' FROM credit_treasury_table t WHERE currency = 'ADC'), '{}'::jsonb),
    'flows', coalesce((SELECT jsonb_agg(x) FROM (SELECT kind, coalesce(pot, '') AS pot, coalesce(source, '') AS source, sum(amount) AS amount, count(*) AS entries
                         FROM credit_treasury_ledger_table WHERE created_at > now() - make_interval(days => LEAST(GREATEST(coalesce(p_days, 30), 1), 365))
                         GROUP BY 1, 2, 3 ORDER BY 1, 4 DESC) x), '[]'::jsonb),
    'recent', coalesce((SELECT jsonb_agg(y) FROM (SELECT created_at, kind, pot, source, amount, note
                          FROM credit_treasury_ledger_table ORDER BY created_at DESC LIMIT 50) y), '[]'::jsonb));
END $f$;

REVOKE ALL ON FUNCTION public._treasury_post(text, numeric, text, uuid, uuid, uuid, text, text), public._treasury_fill(numeric, text, uuid, text),
  public._treasury_expire(), public._income_post(text, text, numeric, text, uuid, uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.income_spend(text, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.income_spend(text, numeric, text) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public._credit_pot_left(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._credit_pot_left(text), public._credit_pot_of(text, text) TO authenticated, service_role;   -- reward_user runs as the player
REVOKE ALL ON FUNCTION public.treasury_fund(numeric, text, text, text), public.treasury_overview(int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.treasury_fund(numeric, text, text, text), public.treasury_overview(int) TO authenticated, service_role;
DROP FUNCTION IF EXISTS public._credit_locked(uuid); DROP FUNCTION IF EXISTS public._credit_unlock_ratio();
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
    -- _treasury_03: a credit is given only from a pot that holds the money (missions, achievements: 30% of game fees)
    IF reward_record.reward_type = 'RewardType.redeem_code'
       AND public._credit_pot_left(public._credit_pot_of(p_source, NULL)) < COALESCE(reward_record.reward_value::numeric, 0) THEN
        result := jsonb_set(result, '{status}', '"RewardStatus.pot_empty"', false);
        RETURN result;
    END IF;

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
CREATE OR REPLACE FUNCTION public.claim_user_streaks(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid := auth.uid();
    result                 JSONB := '{"status": null, "daily_streaks_details": null, "error": null, "called": "3118"}';
    streaks_details        JSONB;
    today_date             DATE        := CURRENT_DATE;
    yesterday_date         DATE        := CURRENT_DATE - INTERVAL '1 day';
    last_streak_date       DATE;
    last_streak_count      INT;
    streak_reached         BOOLEAN;
    current_streak_count   INT         := 1;
    existing_today_record  BOOLEAN     := FALSE;
    reward_data            JSONB;
    expire_time            TIMESTAMPTZ;

    -- Role-driven streak config
    v_paid_amount          NUMERIC;
    v_max_duration         INT;
    v_reward_expires_hour  INT;
BEGIN
    -- _results_06: runs as owner now, so it checks the caller itself (row security no longer does).
    IF auth.uid() IS NULL OR public.is_guest() THEN
        RAISE EXCEPTION 'not_authorized: sign in to claim rewards' USING errcode = '42501';
    END IF;


    -- ── Fetch role-driven streak config for this user ────────────────────────
    SELECT
        rt.roles_streak_amount,
        rt.roles_streak_duration,
        rt.roles_streak_expires
    INTO
        v_paid_amount,
        v_max_duration,
        v_reward_expires_hour
    FROM   public.users_table  ut
    JOIN   public.roles_table  rt ON rt.roles_id = ut.roles_id
    WHERE  ut.users_id = p_user_id;

    -- Fallback if user/role not found
    IF v_max_duration IS NULL THEN
        v_paid_amount         := 0;
        v_max_duration        := 30;
        v_reward_expires_hour := 24;
    END IF;

    -- ── Check if today's record already exists ───────────────────────────────
    SELECT EXISTS(
        SELECT 1 FROM public.daily_streaks_table
        WHERE  users_id    = p_user_id
          AND  streak_date = today_date
    ) INTO existing_today_record;

    -- ── Get most recent streak before today ──────────────────────────────────
    SELECT streak_date, daily_streaks_count
    INTO   last_streak_date, last_streak_count
    FROM   public.daily_streaks_table
    WHERE  users_id    = p_user_id
      AND  streak_date < today_date
      AND  streak_date >= CURRENT_DATE - v_max_duration * INTERVAL '1 day'
    ORDER  BY streak_date DESC
    LIMIT  1;

    IF NOT existing_today_record THEN

        -- ── Calculate streak count ───────────────────────────────────────────
        IF last_streak_date IS NOT NULL THEN
            IF last_streak_date = yesterday_date THEN
                SELECT daily_streaks_reached INTO streak_reached
                FROM   public.daily_streaks_table
                WHERE  users_id    = p_user_id
                  AND  streak_date = yesterday_date;

                -- If yesterday already hit max, reset to 1
                current_streak_count := CASE WHEN streak_reached THEN 1
                                             ELSE last_streak_count + 1 END;
            ELSE
                -- Missed a day — reset
                current_streak_count := 1;
            END IF;
        ELSE
            current_streak_count := 1;
        END IF;

        -- ── Insert today's record ────────────────────────────────────────────
        INSERT INTO public.daily_streaks_table (
            users_id,
            daily_streaks_count,
            daily_streaks_reached,
            streak_date,
            daily_streaks_created_at,
            daily_streaks_awarded
        ) VALUES (
            p_user_id,
            current_streak_count,
            current_streak_count = v_max_duration,
            today_date,
            now()::TEXT,
            CASE WHEN current_streak_count = v_max_duration THEN v_paid_amount ELSE 0.0 END
        )
        RETURNING jsonb_build_object(
            'daily_streaks_count',       current_streak_count,
            'daily_streaks_max',         v_max_duration,
            'daily_streaks_date_number', EXTRACT(DOW FROM CURRENT_TIMESTAMP)::INT + 1,
            'daily_streaks_created_at',  now(),
            'daily_streaks_date',        to_char(today_date, 'YYYY-MM-DD'),
            'daily_streaks_status',      'today',
            'daily_streaks_reached',     current_streak_count = v_max_duration,
            'daily_streaks_awarded',     CASE WHEN current_streak_count = v_max_duration THEN v_paid_amount ELSE 0.0 END,
            'redeem_code_details', jsonb_build_object(
                'redeem_code_id',      NULL,
                'redeem_code_value',   NULL,
                'redeem_code_expires', NULL
            )
        ) INTO streaks_details;

        -- ── Issue redeem code if max streak reached ──────────────────────────
        -- _treasury_03: the streak reward comes from the streak pot (part of 30% of game fees); the day counts regardless
        IF current_streak_count = v_max_duration AND v_paid_amount > 0 AND public._credit_pot_left('streak') >= v_paid_amount THEN
            expire_time := NOW() + v_reward_expires_hour * INTERVAL '1 hour';

            SELECT create_reward_redeem_code(
                p_user_id,
                v_paid_amount,
                'STREAK',
                expire_time,
                'STREAK'
            ) INTO reward_data;

            IF (reward_data->>'redeem_code_id')::UUID IS NOT NULL THEN
                UPDATE public.daily_streaks_table
                SET    daily_streaks_rewarded = TRUE,
                       redeem_code_id         = (reward_data->>'redeem_code_id')::UUID
                WHERE  users_id    = p_user_id
                  AND  streak_date = today_date;

                streaks_details := jsonb_set(streaks_details, '{redeem_code_details}', reward_data::JSONB);
            END IF;
        END IF;

        result := jsonb_set(result, '{daily_streaks_details}', streaks_details, false);
        result := jsonb_set(result, '{status}', '"StreaksReward.success"', false);

    ELSE
        -- ── Return existing today record ─────────────────────────────────────
        SELECT jsonb_build_object(
            'daily_streaks_count',       daily_streaks_count,
            'daily_streaks_max',         v_max_duration,
            'daily_streaks_date_number', EXTRACT(DOW FROM CURRENT_TIMESTAMP)::INT + 1,
            'daily_streaks_created_at',  daily_streaks_created_at,
            'daily_streaks_date',        to_char(today_date, 'YYYY-MM-DD'),
            'daily_streaks_status',      'today',
            'daily_streaks_reached',     daily_streaks_reached,
            'daily_streaks_awarded',     daily_streaks_awarded,
            'redeem_code_details', COALESCE(
                (
                    SELECT jsonb_build_object(
                        'redeem_code_id',      rct.redeem_code_id,
                        'redeem_code_value',   rct.redeem_code_value,
                        'redeem_code_expires', rct.redeem_code_expires
                    )
                    FROM redeem_code_table rct
                    WHERE rct.redeem_code_id = dst.redeem_code_id
                ),
                jsonb_build_object(
                    'redeem_code_id',      NULL,
                    'redeem_code_value',   NULL,
                    'redeem_code_expires', NULL
                )
            )
        ) INTO streaks_details
        FROM public.daily_streaks_table dst
        WHERE users_id    = p_user_id
          AND streak_date = today_date;

        result := jsonb_set(result, '{daily_streaks_details}', streaks_details, false);
        result := jsonb_set(result, '{status}', '"StreaksReward.existing"', false);
    END IF;

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"StreaksReward.error"', false);
        RETURN result;
END;
$function$;
CREATE OR REPLACE FUNCTION public._play_credit(p_user uuid, p_amount numeric, p_title text, p_expires timestamp with time zone, p_source text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_out jsonb; v_try int := 0;
BEGIN
  LOOP
    BEGIN
      INSERT INTO public.redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id,
                                            redeem_code_visible, redeem_code_expires, redeem_code_source)
      VALUES (upper(left(p_title, 7)) || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 9)), p_amount, p_title, p_user,
              FALSE, p_expires, p_source)
      RETURNING jsonb_build_object('redeem_code_id', redeem_code_id, 'redeem_code_value', redeem_code_value, 'redeem_code_expires', redeem_code_expires)
      INTO v_out;
      RETURN v_out;
    EXCEPTION WHEN unique_violation THEN
      v_try := v_try + 1;
      IF v_try > 5 THEN RAISE; END IF;
    WHEN raise_exception THEN
      IF SQLERRM = 'Credit.pot_empty' THEN RETURN NULL; END IF;   -- _treasury_03: no money in this reward's pot
      RAISE;
    END;
  END LOOP;
END;
$function$;
CREATE OR REPLACE FUNCTION public._invite_credit(p_user uuid, p_amount numeric, p_title text, p_expires timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_out jsonb; v_try int := 0;
BEGIN
  LOOP
    BEGIN
      INSERT INTO public.redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id,
                                            redeem_code_visible, redeem_code_expires, redeem_code_source)
      VALUES (upper(left(p_title, 7)) || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 9)), p_amount, p_title, p_user,
              FALSE, p_expires, 'REFERRAL')
      RETURNING jsonb_build_object('redeem_code_id', redeem_code_id, 'redeem_code_value', redeem_code_value, 'redeem_code_expires', redeem_code_expires)
      INTO v_out;
      RETURN v_out;
    EXCEPTION WHEN unique_violation THEN
      v_try := v_try + 1;
      IF v_try > 5 THEN RAISE; END IF;
    WHEN raise_exception THEN
      IF SQLERRM = 'Credit.pot_empty' THEN RETURN NULL; END IF;   -- _treasury_03: no money in this reward's pot
      RAISE;
    END;
  END LOOP;
END;
$function$;
CREATE OR REPLACE FUNCTION public.apply_level_credit(p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  v_rules jsonb := public._level_credit_rules();
  v_per   numeric := (public._level_credit_rules()->>'per_level')::numeric;
  v_level int;
  v_last  int;
  v_code  jsonb;
  v_n     int := 0;
BEGIN
  IF p_user IS NULL OR v_per <= 0 THEN
    RETURN 0;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('level_credit:' || p_user::text));
  v_level := public._user_level(p_user);
  SELECT COALESCE(MAX(level), 1) INTO v_last FROM level_credit_table WHERE users_id = p_user;
  FOR l IN (v_last + 1)..v_level LOOP
    v_code := public._play_credit(p_user, l * v_per, 'LEVEL', now() + (v_rules->>'days')::int * INTERVAL '1 day', 'LEVEL');
    EXIT WHEN v_code IS NULL;   -- _treasury_03: the level pot is empty; this level pays when it refills
    INSERT INTO level_credit_table (users_id, level, amount, redeem_code_id)
    VALUES (p_user, l, l * v_per, (v_code->>'redeem_code_id')::uuid);
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END;
$function$;

DO $t$ DECLARE u uuid; v_code uuid; r jsonb; v numeric; ok boolean;
BEGIN
  SELECT users_id INTO u FROM users_table LIMIT 1;
  -- 1. pots empty: a streak credit is refused, a level credit comes back empty (no error)
  ok := false;
  BEGIN
    INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id, redeem_code_visible, redeem_code_expires, redeem_code_source)
    VALUES ('T3' || substr(md5(random()::text), 1, 10), 50, 'STREAK', u, true, now() + interval '30 days', 'STREAK');
  EXCEPTION WHEN raise_exception THEN ok := SQLERRM = 'Credit.pot_empty'; END;
  IF NOT ok THEN RAISE EXCEPTION 'TEST an unfunded credit was given'; END IF;
  IF _play_credit(u, 100, 'LEVEL', now() + interval '7 days', 'LEVEL') IS NOT NULL THEN RAISE EXCEPTION 'TEST level credit from an empty pot'; END IF;
  -- 2. a game keeps 1000: 300 fills the pots by the split
  IF _treasury_fill(1000, 'fees') <> 200 THEN RAISE EXCEPTION 'TEST fill total'; END IF;
  IF (SELECT jsonb_object_agg(envelope, balance) FROM income_envelope_table) <>
     '{"rewards":0,"salaries":200,"servers":120,"operations":100,"tax":100,"reserve":100,"ceo":100,"growth":80}'::jsonb THEN
    RAISE EXCEPTION 'TEST envelopes %', (SELECT jsonb_object_agg(envelope, balance) FROM income_envelope_table);
  END IF;
  IF _credit_pot_left('streak') <> 40 OR _credit_pot_left('mission') <> 60 OR _credit_pot_left('achievement') <> 60
     OR _credit_pot_left('level') <> 16 OR _credit_pot_left('invite') <> 12 OR _credit_pot_left('report') <> 6 OR _credit_pot_left('promo') <> 6 THEN
    RAISE EXCEPTION 'TEST split %', (SELECT jsonb_object_agg(pot, balance) FROM credit_pot_table);
  END IF;
  -- 3. now the streak credit is given from the streak pot, usable at once
  INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id, redeem_code_visible, redeem_code_expires, redeem_code_source)
  VALUES ('T3' || substr(md5(random()::text), 1, 10), 30, 'STREAK', u, true, now() + interval '30 days', 'STREAK') RETURNING redeem_code_id INTO v_code;
  IF _credit_pot_left('streak') <> 10 OR NOT (SELECT redeem_code_active AND redeem_code_backing = 'backed' FROM redeem_code_table WHERE redeem_code_id = v_code) THEN
    RAISE EXCEPTION 'TEST streak credit from its pot';
  END IF;
  -- 4. unused and expired: back to its pot
  UPDATE redeem_code_table SET redeem_code_expires = now() - interval '1 minute' WHERE redeem_code_id = v_code;
  PERFORM _treasury_expire();
  IF _credit_pot_left('streak') <> 40 THEN RAISE EXCEPTION 'TEST expiry did not return to the pot: %', _credit_pot_left('streak'); END IF;
  -- 5. an advertiser pays 1000: 600 to the advert pot; the 400 cut fills the pots by 120
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  r := treasury_fund(1000, 'advert', 'test campaign');
  IF _credit_pot_left('advert') <> 600 OR _credit_pot_left('streak') <> 40 + 16 THEN RAISE EXCEPTION 'TEST advert %', r; END IF;
  -- envelopes: the advert cut (400) went through the map; a server bill is paid out of its envelope, with its note
  IF (SELECT balance FROM income_envelope_table WHERE envelope = 'ceo') <> 140 THEN RAISE EXCEPTION 'TEST advert cut in the map'; END IF;
  r := income_spend('servers', 50, 'Supabase December');
  IF (r->>'balance')::numeric <> 120 + 48 - 50 THEN RAISE EXCEPTION 'TEST spend %', r; END IF;
  IF (income_spend('rewards', 5, 'x')->>'status') <> 'Income.bad_request' OR (income_spend('servers', 5, ' ')->>'status') <> 'Income.bad_request' THEN
    RAISE EXCEPTION 'TEST spend guard';
  END IF;
  ok := false;
  BEGIN DELETE FROM income_ledger_table; EXCEPTION WHEN OTHERS THEN ok := true; END;
  IF NOT ok THEN RAISE EXCEPTION 'TEST income ledger delete allowed'; END IF;
  -- 6. a sponsor funds a hunt
  r := treasury_fund(500, 'sponsor', 'test hunt', 'hunt');
  IF _credit_pot_left('hunt') <> 500 THEN RAISE EXCEPTION 'TEST hunt %', r; END IF;
  IF (treasury_fund(5, 'owner', NULL, 'nowhere')->>'status') <> 'Treasury.bad_request' THEN RAISE EXCEPTION 'TEST unknown pot accepted'; END IF;
  -- 7. the unlock rule is gone; the balance is the balance
  IF to_regclass('public.credit_lock_table') IS NOT NULL OR (SELECT count(*) FROM pg_trigger WHERE tgname LIKE 'credit_seat_%') > 0 THEN RAISE EXCEPTION 'TEST unlock left'; END IF;
  IF (SELECT string_agg(pg_get_functiondef(oid), '') FROM pg_proc WHERE proname = 'handle_user_payment') LIKE '%credit_locked%' OR pg_get_functiondef('public.get_user_balance(text)'::regprocedure) LIKE '%locked%' THEN
    RAISE EXCEPTION 'TEST unlock still in the money functions';
  END IF;
  RAISE EXCEPTION 'DRYRUN_OK empty pot refuses (level NULL); 1000 kept -> envelopes 200/200/120/100/100/100/100/80, pots 40/60/60/16/12/6/6; streak 30 from its pot; expiry back; advert 600 + cut through the map; server bill 50 recorded; hunt 500; unlock removed';
END $t$;
ROLLBACK;
