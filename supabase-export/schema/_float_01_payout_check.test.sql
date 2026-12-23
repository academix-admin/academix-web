BEGIN;
DROP FUNCTION IF EXISTS public.check_wallet_balance_for_withdrawal(uuid,numeric,numeric);
CREATE OR REPLACE FUNCTION public.check_wallet_balance_for_withdrawal(p_wallet_id uuid, p_amount numeric, p_fw_balance numeric, p_transaction_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_wallet_balance      NUMERIC     := 0;
    v_user_principal      NUMERIC     := 0;
    v_our_profit          NUMERIC     := 0;
    v_float_minimum       NUMERIC     := 0;
    v_float_target        NUMERIC     := 0;
    v_replenish_needed    BOOLEAN     := FALSE;
    v_last_alert_at       TIMESTAMPTZ;
    v_alert_cooldown_ok   BOOLEAN     := FALSE;
    v_settlement_hours    INTEGER     := 24;
    v_net_pending_out     NUMERIC     := 0;
    v_effective_float     NUMERIC     := 0;
    v_float_headroom      NUMERIC     := 0;
    v_db_replenish_flag   BOOLEAN     := FALSE;  -- current persisted flag value
    v_alert_fired         BOOLEAN     := FALSE;  -- TRUE only if stamp actually executed
    can_proceed           BOOLEAN;
    reason                TEXT;
BEGIN
    -- ── 1. Lock wallet balance row ────────────────────────────────────────
    SELECT
        wb.wallet_balance,
        wb.user_principal,
        wb.our_profit,
        wb.wallet_float_minimum,
        wb.wallet_float_target,
        wb.last_alert_at,
        wb.replenish_needed
    INTO
        v_wallet_balance,
        v_user_principal,
        v_our_profit,
        v_float_minimum,
        v_float_target,
        v_last_alert_at,
        v_db_replenish_flag
    FROM public.wallet_balance_table wb
    WHERE wb.payment_wallet_id = p_wallet_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'can_proceed',      FALSE,
            'reason',           'No balance record found for wallet',
            'net_available',    0,
            'fw_balance',       p_fw_balance,
            'effective_float',  p_fw_balance,
            'float_headroom',   0,
            'replenish_needed', FALSE,
            'alert_fired',      FALSE,
            'settlement_hours', 24,
            'float_minimum',    0,
            'float_target',     0,
            'required_amount',  p_amount,
            'safe_balance',     0
        );
    END IF;

    -- ── 2. Settlement hours ───────────────────────────────────────────────
    SELECT COALESCE(pw.wallet_settlement_hours, 24)
    INTO v_settlement_hours
    FROM public.payment_wallet_table pw
    WHERE pw.payment_wallet_id = p_wallet_id;

    -- ── 3. Withdrawals queued but not yet sent (_float_01) ──────────────────
    -- Sent ones carry transaction_external_id and are already off Flutterwave's balance.
    SELECT COALESCE(SUM(ABS(tt.transaction_receiver_amount)), 0)
    INTO v_net_pending_out
    FROM public.transaction_table tt
    JOIN public.payment_profile_table pp
        ON pp.payment_profile_id = tt.payment_profile_receiver_id
    JOIN public.payment_method_table pm
        ON pm.payment_method_id = pp.payment_method_id
    WHERE pm.payment_wallet_id           = p_wallet_id
      AND tt.transaction_type            = 'TransactionType.withdraw'
      AND tt.transaction_receiver_status = 'TransactionStatus.pending'
      AND tt.transaction_external_id IS NULL
      AND (p_transaction_id IS NULL OR tt.transaction_id <> p_transaction_id);

    -- ── 4. Effective float metrics ────────────────────────────────────────
    v_effective_float  := p_fw_balance - v_net_pending_out;
    v_float_headroom   := v_effective_float - v_float_minimum;
    v_replenish_needed := v_effective_float < v_float_minimum;

    -- ── 5. Can this withdrawal proceed? ──────────────────────────────────
    IF p_fw_balance IS NULL THEN
        -- _float_01: never pay out on an unknown balance; the worker retries later.
        can_proceed := FALSE;
        reason := 'Flutterwave balance unknown; retry later';
    ELSIF v_effective_float < p_amount THEN
        can_proceed := FALSE;
        reason := format(
            'FW balance insufficient: available %s (effective %s after %s pending), need %s',
            p_fw_balance, v_effective_float, v_net_pending_out, p_amount
        );
    ELSE
        can_proceed := TRUE;
        reason      := NULL;
    END IF;

    -- ── 6. Replenish flag + alert stamp ───────────────────────────────────
    IF v_replenish_needed THEN
        -- Float is below minimum — check cooldown before stamping alert
        v_alert_cooldown_ok := (
            v_last_alert_at IS NULL
            OR v_last_alert_at < NOW() - INTERVAL '15 minutes'
        );

        IF v_alert_cooldown_ok THEN
            -- Stamp alert: set flag + update timestamp
            UPDATE public.wallet_balance_table
               SET replenish_needed = TRUE,
                   last_alert_at   = NOW(),
                   updated_at      = NOW()
             WHERE payment_wallet_id = p_wallet_id;

            v_alert_fired := TRUE;
        ELSE
            -- Cooldown active — ensure flag is set but don't bump last_alert_at
            IF NOT v_db_replenish_flag THEN
                UPDATE public.wallet_balance_table
                   SET replenish_needed = TRUE,
                       updated_at      = NOW()
                 WHERE payment_wallet_id = p_wallet_id;
            END IF;

            v_alert_fired := FALSE;
        END IF;

    ELSE
        -- Float is healthy — clear the flag if it was previously set
        IF v_db_replenish_flag THEN
            UPDATE public.wallet_balance_table
               SET replenish_needed = FALSE,
                   updated_at      = NOW()
             WHERE payment_wallet_id = p_wallet_id;
        END IF;

        v_alert_fired := FALSE;
    END IF;

    RETURN jsonb_build_object(
        'can_proceed',      can_proceed,
        'reason',           reason,
        'net_available',    v_wallet_balance,
        'user_principal',   v_user_principal,
        'our_profit',       v_our_profit,
        'fw_balance',       p_fw_balance,
        'effective_float',  v_effective_float,
        'net_pending_out',  v_net_pending_out,
        'float_headroom',   v_float_headroom,
        'replenish_needed', v_replenish_needed,
        'alert_fired',      v_alert_fired,        -- TRUE only when stamp actually ran
        'settlement_hours', v_settlement_hours,
        'float_minimum',    v_float_minimum,
        'float_target',     v_float_target,
        'required_amount',  p_amount,
        'safe_balance',     LEAST(v_wallet_balance, p_fw_balance)
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.check_wallet_balance_for_withdrawal(uuid, numeric, numeric, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_wallet_balance_for_withdrawal(uuid, numeric, numeric, uuid) TO service_role;

DO $t$ DECLARE v_w uuid; r jsonb; v_ok boolean;
BEGIN
  SELECT wb.payment_wallet_id INTO v_w FROM wallet_balance_table wb JOIN payment_wallet_table pw ON pw.payment_wallet_id = wb.payment_wallet_id WHERE pw.payment_wallet_currency = 'NGN' LIMIT 1;
  r := check_wallet_balance_for_withdrawal(v_w, 100, NULL);
  IF (r->>'can_proceed')::boolean THEN RAISE EXCEPTION 'TEST unknown balance paid out: %', r; END IF;
  r := check_wallet_balance_for_withdrawal(v_w, 100, 1000000);
  IF NOT (r->>'can_proceed')::boolean THEN RAISE EXCEPTION 'TEST a big balance refused: %', r; END IF;
  r := check_wallet_balance_for_withdrawal(v_w, 100, 50);
  IF (r->>'can_proceed')::boolean THEN RAISE EXCEPTION 'TEST a small balance paid out'; END IF;
  SELECT has_function_privilege('anon', 'public.check_wallet_balance_for_withdrawal(uuid,numeric,numeric,uuid)', 'EXECUTE') INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'TEST anon can still call it'; END IF;
  SELECT has_function_privilege('authenticated', 'public.check_wallet_balance_for_withdrawal(uuid,numeric,numeric,uuid)', 'EXECUTE') INTO v_ok;
  IF v_ok THEN RAISE EXCEPTION 'TEST authenticated can still call it'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK queued-not-sent now: %', r->>'net_pending_out';
END $t$;
ROLLBACK;
