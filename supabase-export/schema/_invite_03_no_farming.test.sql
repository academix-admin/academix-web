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
    -- _invite_03: the share is withdrawable coins, and cash is for adults (D8): an inviter under 18
    -- earns no share (they keep the play credits and the friendship).
    IF v_amount > 0 AND NOT EXISTS (SELECT 1 FROM invite_earning_table WHERE pools_id = p_pool_id AND friend = r.friend)
       AND coalesce((SELECT ut.users_dob::timestamptz <= now() - interval '18 years' FROM users_table ut WHERE ut.users_id = r.inviter), false) THEN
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

    -- 2. The friend's first paid quiz: play credit to both. _invite_03: only a game the inviter wasn't
    --    in, so a free account can't earn it by playing its own inviter.
    IF v_each > 0 AND NOT EXISTS (SELECT 1 FROM invite_bonus_table WHERE friend = r.friend AND kind = 'first_quiz')
       AND NOT EXISTS (SELECT 1 FROM pools_members_table x WHERE x.pools_id = p_pool_id AND x.users_id = r.inviter) THEN
      code := public._invite_credit(r.friend, v_each, 'WELCOME', v_exp);
      INSERT INTO invite_bonus_table (friend, kind, beneficiary, amount, redeem_code_id)
      VALUES (r.friend, 'first_quiz', r.friend, v_each, (code->>'redeem_code_id')::uuid);
      code := public._invite_credit(r.inviter, v_each, 'INVITE', v_exp);
      INSERT INTO invite_bonus_table (friend, kind, beneficiary, amount, redeem_code_id)
      VALUES (r.friend, 'first_quiz', r.inviter, v_each, (code->>'redeem_code_id')::uuid);
    END IF;

    -- 3. _invite_03: the first-deposit credit, held since the deposit, is released once the friend has
    --    played 3 paid games the inviter wasn't in.
    IF EXISTS (SELECT 1 FROM invite_bonus_table WHERE friend = r.friend AND kind = 'first_deposit' AND redeem_code_id IS NULL)
       AND (SELECT count(DISTINCT m.pools_id)
              FROM pools_members_table m
              JOIN pools_table pp ON pp.pools_id = m.pools_id AND pp.pools_paid_at IS NOT NULL
              JOIN challenge_table cc ON cc.challenge_id = pp.challenge_id AND cc.challenge_price > 0
             WHERE m.users_id = r.friend
               AND NOT EXISTS (SELECT 1 FROM pools_members_table y WHERE y.pools_id = m.pools_id AND y.users_id = r.inviter)) >= 3 THEN
      SELECT * INTO code FROM public._invite_credit(r.inviter,
        (SELECT amount FROM invite_bonus_table WHERE friend = r.friend AND kind = 'first_deposit'), 'INVITE', v_exp);
      UPDATE invite_bonus_table SET redeem_code_id = (code->>'redeem_code_id')::uuid
       WHERE friend = r.friend AND kind = 'first_deposit' AND redeem_code_id IS NULL;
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
        -- _invite_03: recorded now, paid once the friend has played 3 paid games without the inviter
        -- (apply_invite_progress), so a deposit made only to trigger the bonus earns nothing.
        INSERT INTO invite_bonus_table (friend, kind, beneficiary, amount, redeem_code_id)
        VALUES (p_user_id, 'first_deposit', referred_id, v_bonus, NULL);
    END IF;
    UPDATE users_table SET users_referred_status = 'Referral.completed' WHERE users_id = p_user_id;
    RETURN expires;
EXCEPTION
    WHEN OTHERS THEN
        RAISE NOTICE 'handle_referral_payment error for user %: %', p_user_id, SQLERRM;
        RETURN NULL;
END;
$function$;

DO $t$
DECLARE v_pool uuid; v_other uuid; v_friend uuid; v_inviter uuid; n_quiz int; v_held int; v_paid int;
BEGIN
  -- a paid 1v1 pool; make one player the other's invited friend (the collusion case)
  SELECT p.pools_id INTO v_pool FROM pools_table p JOIN challenge_table c ON c.challenge_id = p.challenge_id
   WHERE p.pools_paid_at IS NOT NULL AND c.challenge_price > 0
     AND (SELECT count(*) FROM pools_members_table m WHERE m.pools_id = p.pools_id) = 2 ORDER BY p.pools_paid_at DESC LIMIT 1;
  SELECT users_id INTO v_friend FROM pools_members_table WHERE pools_id = v_pool ORDER BY users_id LIMIT 1;
  SELECT users_id INTO v_inviter FROM pools_members_table WHERE pools_id = v_pool AND users_id <> v_friend LIMIT 1;
  DELETE FROM invite_bonus_table WHERE friend = v_friend;
  UPDATE users_table SET users_referred_id = v_inviter, users_referred_status = 'Referral.active' WHERE users_id = v_friend;
  PERFORM public.apply_invite_progress(v_pool);
  SELECT count(*) INTO n_quiz FROM invite_bonus_table WHERE friend = v_friend AND kind = 'first_quiz';
  IF n_quiz <> 0 THEN RAISE EXCEPTION 'first-quiz credit paid on a game against the inviter'; END IF;
  -- a deposit is recorded, held
  PERFORM public.handle_referral_payment(v_friend, 2000, 'TransactionType.top_up', 'TransactionStatus.success');
  SELECT count(*) INTO v_held FROM invite_bonus_table WHERE friend = v_friend AND kind = 'first_deposit' AND redeem_code_id IS NULL;
  IF v_held <> 1 THEN RAISE EXCEPTION 'deposit bonus not held'; END IF;
  PERFORM public.apply_invite_progress(v_pool);
  SELECT count(*) INTO v_paid FROM invite_bonus_table WHERE friend = v_friend AND kind = 'first_deposit' AND redeem_code_id IS NOT NULL;
  RAISE EXCEPTION 'DRYRUN_OK first_quiz_vs_inviter=% deposit_held=% released_after_collusive_game=%', n_quiz, v_held, v_paid;
END $t$;
ROLLBACK;
