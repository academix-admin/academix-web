-- _wallet_01 TEST (dry run): rolled back.
BEGIN;
CREATE TABLE IF NOT EXISTS public.play_credit_setting_table (
  users_id uuid PRIMARY KEY,
  auto_use boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.play_credit_hold_table (
  hold_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  source_code_id uuid NOT NULL REFERENCES public.redeem_code_table(redeem_code_id),
  entry_code_id uuid NOT NULL REFERENCES public.redeem_code_table(redeem_code_id),
  amount numeric NOT NULL CHECK (amount > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  returned_at timestamptz
);
CREATE INDEX IF NOT EXISTS play_credit_hold_source_idx ON public.play_credit_hold_table (source_code_id);
CREATE INDEX IF NOT EXISTS play_credit_hold_entry_idx ON public.play_credit_hold_table (entry_code_id);
ALTER TABLE public.play_credit_setting_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.play_credit_hold_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.play_credit_setting_table, public.play_credit_hold_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._play_credit_lots(p_user uuid)
 RETURNS TABLE(code_id uuid, description text, source text, amount numeric, remaining numeric, expires timestamptz, created_at text, live boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _wallet_01: every credit issued to the player (not entry codes, not codes with winning rules, not
  -- codes used whole the old way), what is left of it after the entries it is paying, and its expiry
  -- (24 hours after a return when it expired while an entry held it).
  SELECT c.redeem_code_id, c.redeem_code_description, c.redeem_code_source, c.redeem_code_amount::numeric,
         GREATEST(c.redeem_code_amount - COALESCE(held.amount, 0), 0)::numeric,
         CASE WHEN c.redeem_code_expires IS NULL THEN NULL
              ELSE GREATEST(c.redeem_code_expires, COALESCE(back.at + interval '24 hours', c.redeem_code_expires)) END,
         c.redeem_code_created_at,
         c.redeem_code_active
           AND GREATEST(c.redeem_code_amount - COALESCE(held.amount, 0), 0) > 0
           AND (c.redeem_code_expires IS NULL
                OR GREATEST(c.redeem_code_expires, COALESCE(back.at + interval '24 hours', c.redeem_code_expires)) > now())
  FROM redeem_code_table c
  LEFT JOIN LATERAL (
    SELECT sum(h.amount) AS amount FROM play_credit_hold_table h
    WHERE h.source_code_id = c.redeem_code_id AND h.returned_at IS NULL
      AND EXISTS (SELECT 1 FROM redeemable_table r WHERE r.redeem_code_id = h.entry_code_id)
  ) held ON true
  LEFT JOIN LATERAL (
    SELECT max(h.returned_at) AS at FROM play_credit_hold_table h
    WHERE h.source_code_id = c.redeem_code_id AND h.returned_at >= c.redeem_code_expires AND h.created_at < c.redeem_code_expires
  ) back ON true
  WHERE c.users_id = p_user
    AND c.redeem_code_source IS DISTINCT FROM 'ENTRY'
    AND c.redeem_code_rule_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM redeemable_table r WHERE r.redeem_code_id = c.redeem_code_id)
$function$;

CREATE OR REPLACE FUNCTION public._play_credit_entry_code(p_user uuid, p_price numeric)
 RETURNS TABLE(code_id uuid, code_value text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: the play credit for one entry, taken soonest-expiry first (a credit can pay part), made
-- into one entry code with a hold on each credit it came from. Nothing when there is no play credit.
DECLARE v_need numeric := p_price; v_take numeric; v_id uuid; v_value text; lot record;
BEGIN
  -- One entry at a time per player, so two joins cannot spend the same credit.
  PERFORM 1 FROM redeem_code_table WHERE users_id = p_user FOR UPDATE;
  FOR lot IN SELECT * FROM _play_credit_lots(p_user) l WHERE l.live
             ORDER BY l.expires NULLS LAST, l.created_at LOOP
    EXIT WHEN v_need <= 0;
    v_take := LEAST(lot.remaining, v_need);
    IF v_id IS NULL THEN
      v_value := 'ENTRY-' || upper(substr(md5(gen_random_uuid()::text), 1, 12));
      INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, redeem_code_description, users_id,
                                     redeem_code_visible, redeem_code_expires, redeem_code_source)
      VALUES (v_value, 0, 'PLAY CREDIT', p_user, FALSE, NULL, 'ENTRY')
      RETURNING redeem_code_id INTO v_id;
    END IF;
    INSERT INTO play_credit_hold_table (users_id, source_code_id, entry_code_id, amount)
    VALUES (p_user, lot.code_id, v_id, v_take);
    v_need := v_need - v_take;
  END LOOP;
  IF v_id IS NULL THEN RETURN; END IF;
  UPDATE redeem_code_table SET redeem_code_amount = floor(p_price - v_need) WHERE redeem_code_id = v_id;
  code_id := v_id; code_value := v_value;
  RETURN NEXT;
END;
$function$;

CREATE OR REPLACE FUNCTION public._play_credit_release()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: an entry code's use was released (left, cancelled, failed join, pool deleted): the credit
-- goes back to where it came from, and the entry code is closed.
BEGIN
  UPDATE play_credit_hold_table SET returned_at = now() WHERE entry_code_id = OLD.redeem_code_id AND returned_at IS NULL;
  UPDATE redeem_code_table SET redeem_code_active = FALSE WHERE redeem_code_id = OLD.redeem_code_id AND redeem_code_source = 'ENTRY';
  RETURN OLD;
END;
$function$;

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
      -- _wallet_01: entry codes are not codes to pick; a credit partly in use is not a whole code
      AND rct.redeem_code_source IS DISTINCT FROM 'ENTRY'
      AND NOT EXISTS (SELECT 1 FROM play_credit_hold_table h
                      WHERE h.source_code_id = rct.redeem_code_id AND h.returned_at IS NULL
                        AND EXISTS (SELECT 1 FROM redeemable_table r WHERE r.redeem_code_id = h.entry_code_id))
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

CREATE OR REPLACE FUNCTION public.play_credit_summary(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: your play credit for the Payment page: the total, the switch, each live credit (where it
-- came from, what is left, when it expires) and the 30 most recent used or expired ones.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Credit.sign_in');
  END IF;
  RETURN (
    WITH l AS (SELECT * FROM _play_credit_lots(v_user))
    SELECT jsonb_build_object(
      'status', 'Credit.ok',
      'auto_use', COALESCE((SELECT auto_use FROM play_credit_setting_table WHERE users_id = v_user), TRUE),
      'balance', COALESCE((SELECT sum(remaining) FROM l WHERE live), 0),
      'next_expiry', (SELECT min(expires) FROM l WHERE live),
      'credits', COALESCE((SELECT jsonb_agg(jsonb_build_object('id', code_id, 'description', description, 'source', source,
                'amount', amount, 'remaining', remaining, 'expires', expires, 'created_at', created_at) ORDER BY expires NULLS LAST, created_at)
                FROM l WHERE live), '[]'::jsonb),
      'history', COALESCE((SELECT jsonb_agg(x.j ORDER BY x.created_at DESC) FROM (
                SELECT jsonb_build_object('id', code_id, 'description', description, 'source', source, 'amount', amount,
                  'remaining', remaining, 'expires', expires, 'created_at', created_at,
                  'state', CASE WHEN remaining <= 0 THEN 'used' ELSE 'expired' END) AS j, created_at
                FROM l WHERE NOT live ORDER BY created_at DESC LIMIT 30) x), '[]'::jsonb)));
END;
$function$;

CREATE OR REPLACE FUNCTION public.play_credit_set_auto(p_on boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: the "Use play credit for entries" switch.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Credit.sign_in');
  END IF;
  INSERT INTO play_credit_setting_table (users_id, auto_use) VALUES (v_user, COALESCE(p_on, TRUE))
  ON CONFLICT (users_id) DO UPDATE SET auto_use = EXCLUDED.auto_use, updated_at = now();
  RETURN jsonb_build_object('status', 'Credit.saved', 'auto_use', COALESCE(p_on, TRUE));
END;
$function$;

DROP TRIGGER IF EXISTS play_credit_release ON public.redeemable_table;
CREATE TRIGGER play_credit_release AFTER DELETE ON public.redeemable_table FOR EACH ROW EXECUTE FUNCTION public._play_credit_release();
REVOKE ALL ON FUNCTION public._play_credit_lots(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._play_credit_entry_code(uuid, numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._play_credit_release() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.play_credit_summary(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.play_credit_summary(text) TO authenticated;
REVOKE ALL ON FUNCTION public.play_credit_set_auto(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.play_credit_set_auto(boolean) TO authenticated;

DO $test$
DECLARE v_user uuid; v_ch uuid; v_price int; b0 numeric; b1 numeric; b2 numeric; r jsonb; s jsonb;
        c1 uuid; c2 uuid; v_red uuid; v_entry uuid; v_tx uuid; bal0 numeric; bal1 numeric; v_val text; r2 jsonb;
BEGIN
  -- A player with balance, and a paid challenge.
  SELECT users_id INTO v_user FROM personal.users_balance_table ORDER BY users_balance_amount DESC LIMIT 1;
  SELECT challenge_id, challenge_price INTO v_ch, v_price FROM challenge_table WHERE challenge_price > 0 ORDER BY challenge_price LIMIT 1;
  SELECT users_balance_amount INTO bal0 FROM personal.users_balance_table WHERE users_id = v_user;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_user, 'role', 'authenticated')::text, true);
  b0 := (play_credit_summary('en')->>'balance')::numeric;

  -- Two credits: a small one expiring soon, a bigger one later; together more than the entry.
  c1 := (_play_credit(v_user, GREATEST(1, v_price / 3), 'TEST', now() + interval '2 days', 'TEST')->>'redeem_code_id')::uuid;
  c2 := (_play_credit(v_user, v_price, 'TEST', now() + interval '5 days', 'TEST')->>'redeem_code_id')::uuid;
  b1 := (play_credit_summary('en')->>'balance')::numeric;
  IF b1 <> b0 + GREATEST(1, v_price / 3) + v_price THEN RAISE EXCEPTION 'TEST: balance % -> %', b0, b1; END IF;

  -- Switch off: no credit used.
  PERFORM play_credit_set_auto(false);
  -- (not charging with it off; checked by reading the setting)
  IF (play_credit_summary('en')->>'auto_use')::boolean THEN RAISE EXCEPTION 'TEST: switch'; END IF;
  PERFORM play_credit_set_auto(true);

  -- Entry: credit pays it all, the soonest-expiring first.
  r := charge_user_quiz_pool(v_user, v_ch, 'en', '', '', '', NULL);
  IF r->>'status' <> 'Payment.success' OR r->>'redeemable_id' IS NULL THEN RAISE EXCEPTION 'TEST: charge %', r; END IF;
  IF (r->'transaction_details') IS NOT NULL AND (r->'transaction_details'->>'transaction_id') IS NOT NULL THEN RAISE EXCEPTION 'TEST: paid from balance though credit covered it: %', r; END IF;
  v_red := (r->>'redeemable_id')::uuid;
  SELECT redeem_code_id INTO v_entry FROM redeemable_table WHERE redeemable_id = v_red;
  IF (SELECT remaining FROM _play_credit_lots(v_user) WHERE code_id = c1) <> 0 THEN RAISE EXCEPTION 'TEST: soonest credit not used first'; END IF;
  b2 := (play_credit_summary('en')->>'balance')::numeric;
  IF b2 <> b1 - v_price THEN RAISE EXCEPTION 'TEST: after entry % expected %', b2, b1 - v_price; END IF;

  -- The entry code cannot be picked or reused.
  SELECT redeem_code_value INTO v_val FROM redeem_code_table WHERE redeem_code_id = v_entry;
  r2 := charge_user_quiz_pool(v_user, v_ch, 'en', '', '', '', v_val);
  IF r2->>'redeem_code_id' IS NOT NULL OR (r2->>'redeemable_id') IS NOT NULL AND (r2->>'redeemable_id')::uuid IN (SELECT redeemable_id FROM redeemable_table WHERE redeem_code_id = v_entry AND redeemable_id <> v_red) THEN
    RAISE EXCEPTION 'TEST: entry code reused: %', r2;
  END IF;
  -- tidy that second charge (it paid from credit or balance as a normal entry)
  DELETE FROM transaction_table WHERE transaction_id = (r2->'transaction_details'->>'transaction_id')::uuid;
  DELETE FROM redeemable_table WHERE redeemable_id = (r2->>'redeemable_id')::uuid;

  -- Leaving gives it back; c1 expires while held and comes back with 24 hours.
  UPDATE redeem_code_table SET redeem_code_expires = now() - interval '1 minute' WHERE redeem_code_id = c1;
  UPDATE play_credit_hold_table SET created_at = now() - interval '1 hour' WHERE entry_code_id = v_entry;
  DELETE FROM redeemable_table WHERE redeemable_id = v_red;
  IF (SELECT redeem_code_active FROM redeem_code_table WHERE redeem_code_id = v_entry) THEN RAISE EXCEPTION 'TEST: entry code still open'; END IF;
  IF NOT (SELECT live FROM _play_credit_lots(v_user) WHERE code_id = c1) THEN RAISE EXCEPTION 'TEST: expired-while-held credit not given 24 h'; END IF;
  IF (play_credit_summary('en')->>'balance')::numeric <> b1 THEN RAISE EXCEPTION 'TEST: not all credit back: % vs %', play_credit_summary('en')->>'balance', b1; END IF;

  -- Part credit, part balance: only the small credit live.
  UPDATE redeem_code_table SET redeem_code_active = FALSE WHERE redeem_code_id = c2;
  UPDATE redeem_code_table SET redeem_code_active = FALSE WHERE users_id = v_user AND redeem_code_id NOT IN (c1, c2) AND redeem_code_source IS DISTINCT FROM 'ENTRY';
  r := charge_user_quiz_pool(v_user, v_ch, 'en', '', '', '', NULL);
  v_tx := (r->'transaction_details'->>'transaction_id')::uuid;
  IF r->>'status' <> 'Payment.success' OR v_tx IS NULL OR r->>'redeemable_id' IS NULL THEN RAISE EXCEPTION 'TEST: part charge %', r; END IF;
  IF (SELECT transaction_sender_amount FROM transaction_table WHERE transaction_id = v_tx) IS NOT NULL
     AND abs((SELECT transaction_sender_amount FROM transaction_table WHERE transaction_id = v_tx)) <> v_price - GREATEST(1, v_price / 3) THEN
    RAISE EXCEPTION 'TEST: balance part %', (SELECT transaction_sender_amount FROM transaction_table WHERE transaction_id = v_tx);
  END IF;
  RAISE EXCEPTION 'DRYRUN_OK price=% credit_before=% after_entry=% back=% part_tx=%', v_price, b1, b2, play_credit_summary('en')->>'balance', v_tx IS NOT NULL;
END
$test$;
ROLLBACK;
