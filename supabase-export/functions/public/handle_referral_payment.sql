-- schema:   public
-- function: handle_referral_payment(p_user_id uuid, p_amount numeric, p_type text, p_status text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
