-- Puts back what was live before _launch_07. Credit already given stays with the player and expires as usual.
BEGIN;
CREATE OR REPLACE FUNCTION public._invite_rules()
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'share', 0.15,            -- of a friend's part of a paid pool's platform charge, for as long as they play (_earn_02: was 0.05)
    'first_quiz_each', 50,    -- play credit to the friend and to the inviter, after the friend's first paid quiz
    'deposit_rate', 0.10,     -- of the friend's first deposit, to the inviter as play credit...
    'deposit_cap', 300,       -- ...up to this
    'credit_days', 7)         -- play credit lasts this long
$function$;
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
DROP FUNCTION IF EXISTS public.first_game_report(), public.first_game_claim(), public.first_game_offer(), public._first_game_offer(uuid), public._first_game_on();
DROP TABLE IF EXISTS public.first_game_table;
UPDATE platform_config_table SET config_value = 'MINI' WHERE config_key = 'scheduled_game_challenge' AND config_value = 'STARTER';
DELETE FROM platform_config_table WHERE config_key LIKE 'first_game%';
-- Games already played as STARTER keep their challenge; it is only hidden.
UPDATE challenge_table SET challenge_visible = false WHERE challenge_identity->>'en' = 'STARTER';
DELETE FROM challenge_table c WHERE c.challenge_identity->>'en' = 'STARTER' AND NOT EXISTS (SELECT 1 FROM pools_table p WHERE p.challenge_id = c.challenge_id) AND NOT EXISTS (SELECT 1 FROM scheduled_game_table s WHERE s.challenge_id = c.challenge_id);
COMMIT;
