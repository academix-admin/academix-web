BEGIN;
CREATE OR REPLACE FUNCTION public.apply_invite_progress(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  v_rules  jsonb := public._invite_rules();
  v_pool   pools_table;
  v_price  numeric;
  v_count  int;
  v_part   numeric;
  v_amount numeric;
  v_total  numeric := 0;
  v_each   numeric := (public._invite_rules()->>'first_quiz_each')::numeric;
  v_exp    timestamptz := now() + (public._invite_rules()->>'credit_days')::int * INTERVAL '1 day';
  r        record;
  s_prof   jsonb;
  r_prof   jsonb;
  tx       jsonb;
  code     jsonb;
BEGIN
  SELECT * INTO v_pool FROM pools_table WHERE pools_id = p_pool_id;
  IF NOT FOUND OR v_pool.pools_paid_at IS NULL THEN
    RETURN;
  END IF;
  SELECT ct.challenge_price INTO v_price FROM challenge_table ct WHERE ct.challenge_id = v_pool.challenge_id;
  SELECT count(*) INTO v_count FROM pools_members_table WHERE pools_id = p_pool_id;
  IF v_count = 0 OR coalesce(v_price, 0) <= 0 THEN
    RETURN;                                             -- free pools earn nothing
  END IF;
  v_part := coalesce(v_pool.pools_dev_charge, 0) / v_count;

  FOR r IN
    SELECT DISTINCT pmt.users_id AS friend, u.users_referred_id AS inviter
      FROM pools_members_table pmt
      JOIN users_table u ON u.users_id = pmt.users_id
      JOIN users_table i ON i.users_id = u.users_referred_id
     WHERE pmt.pools_id = p_pool_id AND u.users_referred_id <> pmt.users_id
  LOOP
    -- 1. The inviter's share of this friend's part of the charge.
    v_amount := round(v_part * (v_rules->>'share')::numeric, 2);
    IF v_amount > 0 AND NOT EXISTS (SELECT 1 FROM invite_earning_table WHERE pools_id = p_pool_id AND friend = r.friend) THEN
      SELECT * INTO r_prof FROM create_or_get_academix_profile(r.inviter);
      SELECT * INTO s_prof FROM create_or_get_wallet_profile(r.inviter, '', '', '', '');
      IF r_prof IS NOT NULL AND s_prof IS NOT NULL THEN
        SELECT * INTO tx FROM handle_user_payment(
          r.inviter, (s_prof->>'payment_profile_id')::uuid, (r_prof->>'payment_profile_id')::uuid,
          v_amount, 'TransactionType.participation', 'en', '', '', '', '');
        IF tx->>'status' = 'Payment.success' THEN
          INSERT INTO invite_earning_table (pools_id, inviter, friend, charge_part, amount, transaction_id)
          VALUES (p_pool_id, r.inviter, r.friend, v_part, v_amount, (tx->'transaction_details'->>'transaction_id')::uuid);
          v_total := v_total + v_amount;
        ELSE
          RAISE WARNING 'apply_invite_progress: payment to % for pool % failed: %', r.inviter, p_pool_id, tx->>'status';
        END IF;
      END IF;
    END IF;

    -- 2. The friend's first paid quiz: play credit to both.
    IF v_each > 0 AND NOT EXISTS (SELECT 1 FROM invite_bonus_table WHERE friend = r.friend AND kind = 'first_quiz') THEN
      code := public._invite_credit(r.friend, v_each, 'WELCOME', v_exp);
      INSERT INTO invite_bonus_table (friend, kind, beneficiary, amount, redeem_code_id)
      VALUES (r.friend, 'first_quiz', r.friend, v_each, (code->>'redeem_code_id')::uuid);
      code := public._invite_credit(r.inviter, v_each, 'INVITE', v_exp);
      INSERT INTO invite_bonus_table (friend, kind, beneficiary, amount, redeem_code_id)
      VALUES (r.friend, 'first_quiz', r.inviter, v_each, (code->>'redeem_code_id')::uuid);
    END IF;
  END LOOP;

  IF v_total > 0 THEN
    UPDATE pools_table SET pools_platform_kept = coalesce(pools_platform_kept, 0) - v_total WHERE pools_id = p_pool_id;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.handle_referral_payment(p_user_id uuid, p_amount numeric, p_type text, p_status text)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _invite_01: any first deposit pays the inviter 10% of it (up to 300), as play credit for 7 days. A
-- small first deposit no longer fails the invite; invites marked failed under the old rule count again.
DECLARE
    v_rules         JSONB := public._invite_rules();
    referred_status TEXT;
    referred_id     UUID;
    v_bonus         NUMERIC;
    v_code          JSONB;
    expires         TIMESTAMPTZ;
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    IF p_type <> 'TransactionType.top_up' OR p_status <> 'TransactionStatus.success' THEN
        RETURN NULL;
    END IF;
    SELECT ut.users_referred_id, ut.users_referred_status INTO referred_id, referred_status
      FROM users_table ut WHERE ut.users_id = p_user_id;
    IF referred_id IS NULL OR referred_id = p_user_id OR referred_status NOT IN ('Referral.active', 'Referral.failed') THEN
        RETURN NULL;
    END IF;
    IF EXISTS (SELECT 1 FROM invite_bonus_table WHERE friend = p_user_id AND kind = 'first_deposit') THEN
        RETURN NULL;
    END IF;
    v_bonus := least((v_rules->>'deposit_cap')::numeric, round(abs(coalesce(p_amount, 0)) * (v_rules->>'deposit_rate')::numeric));
    expires := now() + (v_rules->>'credit_days')::int * INTERVAL '1 day';
    IF v_bonus > 0 THEN
        v_code := public._invite_credit(referred_id, v_bonus, 'INVITE', expires);
        INSERT INTO invite_bonus_table (friend, kind, beneficiary, amount, redeem_code_id)
        VALUES (p_user_id, 'first_deposit', referred_id, v_bonus, (v_code->>'redeem_code_id')::uuid);
    END IF;
    UPDATE users_table SET users_referred_status = 'Referral.completed' WHERE users_id = p_user_id;
    RETURN expires;
EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'handle_referral_payment error for user %: %', p_user_id, SQLERRM;
        RETURN NULL;
END;
$function$;
COMMIT;
