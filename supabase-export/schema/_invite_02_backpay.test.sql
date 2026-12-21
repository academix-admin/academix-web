-- _invite_02: the inviters the old referral bonus never paid (owner, 21 Dec 2026). The old
-- handle_referral_payment wrote a column that doesn't exist, so every bonus failed silently while the
-- invite was still marked completed. Each such inviter gets the new rule now: 10% of the friend's
-- first successful deposit, up to 300, as 7-day play credit (the bonus ledger records it). Idempotent.
BEGIN;
DO $$
DECLARE r record; v_bonus numeric; v_code jsonb; v_n int := 0;
BEGIN
  FOR r IN
    SELECT u.users_id AS friend, u.users_referred_id AS inviter,
           (SELECT tt.transaction_receiver_amount
              FROM public.transaction_table tt
              JOIN public.payment_profile_table ppt ON ppt.payment_profile_id = tt.payment_profile_receiver_id
             WHERE ppt.users_id = u.users_id AND tt.transaction_type = 'TransactionType.top_up'
               AND tt.transaction_receiver_status = 'TransactionStatus.success'
             ORDER BY tt.transaction_created_at LIMIT 1) AS first_deposit
      FROM public.users_table u
     WHERE u.users_referred_status = 'Referral.completed' AND u.users_referred_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.invite_bonus_table b WHERE b.friend = u.users_id AND b.kind = 'first_deposit')
  LOOP
    v_bonus := least(300, round(abs(coalesce(r.first_deposit, 0)) * 0.10));
    IF v_bonus > 0 THEN
      v_code := public._invite_credit(r.inviter, v_bonus, 'INVITE', now() + interval '7 days');
      INSERT INTO public.invite_bonus_table (friend, kind, beneficiary, amount, redeem_code_id)
      VALUES (r.friend, 'first_deposit', r.inviter, v_bonus, (v_code->>'redeem_code_id')::uuid);
      v_n := v_n + 1;
    END IF;
    RAISE NOTICE 'friend % first deposit % bonus %', r.friend, r.first_deposit, v_bonus;
  END LOOP;
  RAISE EXCEPTION 'DRYRUN_OK paid %', v_n;
END $$;
ROLLBACK;
