-- _invite_01 TEST: the migration and checks in one transaction that always ends in DRYRUN_OK (or a real
-- error), so nothing is kept. Uses a real paid pool's members with an invite pointed at a real user.
BEGIN;


CREATE TABLE public.invite_earning_table (
  invite_earning_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pools_id          uuid NOT NULL REFERENCES public.pools_table (pools_id),
  inviter           uuid NOT NULL REFERENCES public.users_table (users_id),
  friend            uuid NOT NULL REFERENCES public.users_table (users_id),
  charge_part       numeric NOT NULL,
  amount            numeric NOT NULL CHECK (amount > 0),
  transaction_id    uuid,
  created           timestamptz NOT NULL DEFAULT now(),
  UNIQUE (pools_id, friend)
);
CREATE INDEX invite_earning_inviter_idx ON public.invite_earning_table (inviter, created DESC);

CREATE TABLE public.invite_bonus_table (
  friend         uuid NOT NULL REFERENCES public.users_table (users_id),
  kind           text NOT NULL CHECK (kind IN ('first_quiz', 'first_deposit')),
  beneficiary    uuid NOT NULL REFERENCES public.users_table (users_id),
  amount         numeric NOT NULL,
  redeem_code_id uuid,
  created        timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (friend, kind, beneficiary)
);
CREATE INDEX invite_bonus_beneficiary_idx ON public.invite_bonus_table (beneficiary);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['invite_earning_table', 'invite_bonus_table'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
  END LOOP;
END $$;

-- The rules, in one place (the owner's decisions of 21 Dec 2026).
CREATE OR REPLACE FUNCTION public._invite_rules()
 RETURNS jsonb
 LANGUAGE sql IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'share', 0.05,            -- of a friend's part of a paid pool's platform charge, for as long as they play
    'first_quiz_each', 50,    -- play credit to the friend and to the inviter, after the friend's first paid quiz
    'deposit_rate', 0.10,     -- of the friend's first deposit, to the inviter as play credit...
    'deposit_cap', 300,       -- ...up to this
    'credit_days', 7)         -- play credit lasts this long
$function$;

-- Play credit: a redeem code only spendable on quiz entries, recorded in the bonus ledger (source
-- REFERRAL fires after_redeem_code_insert_referral_ledger). Written directly, never through a
-- caller-facing function, so the owner is always the person named.
CREATE OR REPLACE FUNCTION public._invite_credit(p_user uuid, p_amount numeric, p_title text, p_expires timestamptz)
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
    END;
  END LOOP;
END;
$function$;

-- After a paid pool is paid out: each player who was invited earns their inviter 5% of the player's
-- part of the platform charge (withdrawable coins, from the platform's share; the pool's
-- platform_kept goes down by the same), and a friend's first paid quiz gives both of them play credit.
-- Idempotent: one earning per pool and friend, one first-quiz credit per friend.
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

REVOKE ALL ON FUNCTION public._invite_rules() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._invite_credit(uuid, numeric, text, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.apply_invite_progress(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_invite_progress(uuid) TO service_role;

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

CREATE OR REPLACE FUNCTION public.gamify_pool_quiz(p_pool_id uuid, jwt_token text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  results JSONB[]; 
  result JSONB;
  member UUID;
  member_id UUID;
  member_rank INT;
  member_category TEXT;
  pool_data RECORD;
BEGIN

    SELECT * INTO pool_data FROM pools_table WHERE pools_id = p_pool_id FOR UPDATE;
    
    IF NOT FOUND OR pool_data.pools_paid_at IS NULL OR pool_data.pools_gamified_at IS NOT NULL THEN 
      RETURN;
    END IF;
     
    -- Get all members 
    SELECT array_agg(
      jsonb_build_object(
        'users_id', pmt.users_id,
        'member_id',pmt.pools_members_id,
        'rank', pmt.pools_members_rank,
        'category',pmt.pools_members_category
      )                    
    ) INTO results
    FROM pools_members_table pmt
    WHERE pmt.pools_id = p_pool_id;

    -- _results_02: a pool with no members is just marked (array_length of an empty array is NULL).
    FOR i IN 1..COALESCE(array_length(results, 1), 0) LOOP
      result := results[i];
      member_id := (result->>'member_id')::UUID;
      member := (result->>'users_id')::UUID;
      member_rank := (result->>'rank')::INT;  
      member_category := (result->>'category')::TEXT;


      -- _results_02: missions and achievements in this transaction (they were fire-and-forget
      -- async_rpc calls, and the pool was marked gamified whether or not they landed). Progress is
      -- no longer sent: get_user_engagement reads the quiz records (_results_01).
      PERFORM public.apply_mission_progress(
            member,
            jsonb_build_object('types', to_jsonb(array['MissionType.first_quiz']))
      );
      PERFORM public.apply_achievements_progress(
            member,
            jsonb_build_object(
              'types', to_jsonb(array['AchievementType.first_top']),
              'rank_category', member_category
            )
      );

    END LOOP;

    -- _invite_01: the inviters' share of this pool's charge and the first-paid-quiz credits, in this
    -- transaction (idempotent per pool and friend).
    PERFORM public.apply_invite_progress(p_pool_id);

    -- Mark pool as gamified
    UPDATE pools_table 
    SET pools_gamified_at = clock_timestamp()
    WHERE pools_id = pool_data.pools_id;

    RETURN;
END;
$function$;

CREATE OR REPLACE FUNCTION public._friend_row(p_me uuid, p_other uuid, p_status text, p_requested_by uuid, p_since timestamp with time zone, p_source text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'users_id', u.users_id,
    'names', u.users_names,
    'username', u.users_username,
    'image', u.users_image,
    'status', p_status,                                  -- active | pending | none
    'incoming', p_status = 'pending' AND p_requested_by <> p_me,
    'since', p_since,
    'source', p_source,
    'invited_by_me', u.users_referred_id = p_me,
    'invited_me', me.users_referred_id = u.users_id,
    'invite_status', CASE WHEN u.users_referred_id = p_me THEN u.users_referred_status END,
    -- _invite_01: for a friend you invited, what their games have earned you and their first steps.
    'earned', CASE WHEN u.users_referred_id = p_me THEN
      (SELECT coalesce(sum(e.amount), 0) FROM public.invite_earning_table e WHERE e.inviter = p_me AND e.friend = u.users_id) END,
    'first_quiz', EXISTS (SELECT 1 FROM public.invite_bonus_table b WHERE b.friend = u.users_id AND b.kind = 'first_quiz'),
    'first_deposit', EXISTS (SELECT 1 FROM public.invite_bonus_table b WHERE b.friend = u.users_id AND b.kind = 'first_deposit'))
  FROM public.users_table u, public.users_table me
  WHERE u.users_id = p_other AND me.users_id = p_me
$function$;

CREATE OR REPLACE FUNCTION public.friends_list(p_tab text DEFAULT 'friends'::text, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_id uuid DEFAULT NULL::uuid, p_search text DEFAULT NULL::text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_limit int := greatest(1, least(coalesce(p_limit, 20), 50));
  v_search text := nullif(btrim(coalesce(p_search, '')), '');
  v_rows jsonb;
  v_more boolean;
BEGIN
  WITH mine AS (
    SELECT CASE WHEN f.friend_low = v_me THEN f.friend_high ELSE f.friend_low END AS other, f.*
      FROM public.friend_table f
     WHERE v_me IN (f.friend_low, f.friend_high)
  ),
  played AS (
    -- People with accounts who played my shared quizzes, and makers of the quizzes I played.
    SELECT a.share_attempt_player AS other, max(a.share_attempt_started) AS at
      FROM public.share_attempt_table a
      JOIN public.share_quiz_table q ON q.share_quiz_id = a.share_quiz_id
     WHERE q.share_quiz_owner = v_me AND NOT a.share_attempt_guest AND a.share_attempt_player <> v_me
     GROUP BY a.share_attempt_player
    UNION ALL
    SELECT q.share_quiz_owner, max(a.share_attempt_started)
      FROM public.share_attempt_table a
      JOIN public.share_quiz_table q ON q.share_quiz_id = a.share_quiz_id
     WHERE a.share_attempt_player = v_me AND q.share_quiz_owner <> v_me
     GROUP BY q.share_quiz_owner
  ),
  picked AS (
    SELECT m.other, coalesce(m.friend_since, m.friend_created) AS at, m.friend_status AS status,
           m.friend_requested_by AS requested_by, m.friend_since AS since, m.friend_source AS source,
           CASE WHEN m.friend_requested_by <> v_me THEN 0 ELSE 1 END AS rank_group
      FROM mine m
     WHERE (p_tab = 'friends' AND m.friend_status = 'active')
        OR (p_tab = 'requests' AND m.friend_status = 'pending')
    UNION ALL
    SELECT p.other, max(p.at), 'none', NULL::uuid, NULL::timestamptz, NULL::text, 0
      FROM played p
     WHERE p_tab = 'suggested'
       AND NOT EXISTS (SELECT 1 FROM mine m WHERE m.other = p.other)
       AND EXISTS (SELECT 1 FROM public.users_table u WHERE u.users_id = p.other)
     GROUP BY p.other
  ),
  page AS (
    SELECT pk.*
      FROM picked pk
      JOIN public.users_table u ON u.users_id = pk.other
     WHERE (v_search IS NULL OR u.users_names ILIKE '%' || v_search || '%' OR u.users_username ILIKE '%' || v_search || '%')
       AND (p_before IS NULL OR (pk.at, pk.other) < (p_before, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
     ORDER BY pk.rank_group, pk.at DESC, pk.other DESC
     LIMIT v_limit + 1
  ),
  numbered AS (
    SELECT page.*, row_number() OVER (ORDER BY rank_group, at DESC, other DESC) AS rn FROM page
  )
  SELECT coalesce(jsonb_agg(public._friend_row(v_me, other, status, requested_by, since, source) || jsonb_build_object('at', at)
                            ORDER BY rn) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM numbered;

  RETURN jsonb_build_object(
    'rows', v_rows,
    'more', coalesce(v_more, false),
    'counts', jsonb_build_object(
      'friends',  (SELECT count(*) FROM public.friend_table f WHERE v_me IN (f.friend_low, f.friend_high) AND f.friend_status = 'active'),
      'requests', (SELECT count(*) FROM public.friend_table f WHERE v_me IN (f.friend_low, f.friend_high) AND f.friend_status = 'pending' AND f.friend_requested_by <> v_me),
      'invited',  (SELECT count(*) FROM public.users_table u WHERE u.users_referred_id = v_me),
      -- _invite_01: what inviting has brought you.
      'earned_total', (SELECT coalesce(sum(amount), 0) FROM public.invite_earning_table WHERE inviter = v_me),
      'earned_month', (SELECT coalesce(sum(amount), 0) FROM public.invite_earning_table WHERE inviter = v_me AND created >= date_trunc('month', now())),
      'credit_total', (SELECT coalesce(sum(amount), 0) FROM public.invite_bonus_table WHERE beneficiary = v_me)));
END;
$function$;

-- Invites failed under the old rule (first deposit under 1,000) count again.
UPDATE public.users_table SET users_referred_status = 'Referral.active' WHERE users_referred_status = 'Referral.failed';


DO $t$
DECLARE v_pool uuid; v_friend uuid; v_inviter uuid; v_before numeric; v_after numeric; v_earn numeric; v_n int; v_bonus int; v_dep timestamptz; v_dep_amt numeric;
BEGIN
  SELECT p.pools_id INTO v_pool FROM pools_table p JOIN challenge_table c ON c.challenge_id = p.challenge_id
   WHERE p.pools_paid_at IS NOT NULL AND c.challenge_price > 0 AND coalesce(p.pools_dev_charge, 0) > 0
     AND EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = p.pools_id)
   ORDER BY p.pools_paid_at DESC LIMIT 1;
  IF v_pool IS NULL THEN RAISE EXCEPTION 'no paid pool to test with'; END IF;
  SELECT m.users_id INTO v_friend FROM pools_members_table m WHERE m.pools_id = v_pool LIMIT 1;
  SELECT u.users_id INTO v_inviter FROM users_table u WHERE u.users_id <> v_friend
     AND NOT EXISTS (SELECT 1 FROM pools_members_table m WHERE m.pools_id = v_pool AND m.users_id = u.users_id) LIMIT 1;
  UPDATE users_table SET users_referred_id = v_inviter, users_referred_status = 'Referral.active' WHERE users_id = v_friend;
  SELECT pools_platform_kept INTO v_before FROM pools_table WHERE pools_id = v_pool;
  PERFORM public.apply_invite_progress(v_pool);
  PERFORM public.apply_invite_progress(v_pool);            -- twice: idempotent
  SELECT count(*), coalesce(sum(amount), 0) INTO v_n, v_earn FROM invite_earning_table WHERE pools_id = v_pool AND friend = v_friend;
  SELECT count(*) INTO v_bonus FROM invite_bonus_table WHERE friend = v_friend AND kind = 'first_quiz';
  SELECT pools_platform_kept INTO v_after FROM pools_table WHERE pools_id = v_pool;
  IF v_n <> 1 OR v_bonus <> 2 THEN RAISE EXCEPTION 'earning rows %, first-quiz credits %', v_n, v_bonus; END IF;
  IF round(coalesce(v_before, 0) - coalesce(v_after, 0), 2) <> round(v_earn, 2) THEN RAISE EXCEPTION 'platform kept % -> %, earned %', v_before, v_after, v_earn; END IF;
  -- A first deposit of 500 (under the old 1,000): 10% = 50 to the inviter, and the invite completes.
  v_dep := public.handle_referral_payment(v_friend, 500, 'TransactionType.top_up', 'TransactionStatus.success');
  SELECT amount INTO v_dep_amt FROM invite_bonus_table WHERE friend = v_friend AND kind = 'first_deposit';
  IF v_dep IS NULL OR v_dep_amt <> 50 THEN RAISE EXCEPTION 'first deposit bonus % %', v_dep, v_dep_amt; END IF;
  IF public.handle_referral_payment(v_friend, 5000, 'TransactionType.top_up', 'TransactionStatus.success') IS NOT NULL THEN
    RAISE EXCEPTION 'second deposit paid again'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK pool_charge_part_paid=% first_quiz_credits=% platform_kept_down_by=% deposit_bonus=%',
    v_earn, v_bonus, round(coalesce(v_before, 0) - coalesce(v_after, 0), 2), v_dep_amt;
END $t$;
ROLLBACK;
