-- _launch_07: the first game. OFF until the owner turns it on (see _launch_README.md, "Turning on the first game": _first_game_on.sql).
-- Amounts chosen by modelling, 25 Dec 2026 (ACADEMIX_PLAN X.3):
--   STARTER, a 200-coin game (about N286) for the daily 8pm: a N1,000 top-up plays about 10, and none of MINI.
--   A new player's first game: free (200) when a friend invited them, half (100) when they came alone.
--   The inviter gets 100 once the friend has played a quiz with their own coins (was 50 + 50 on any first quiz).
-- It is ordinary play credit from the promo pot, so joining and paying are untouched, an empty pot pauses it, and what
-- nobody uses goes back to the pot after 3 days. Academix can never lose more than is in the pot.
BEGIN;
INSERT INTO platform_config_table (config_key, config_value, config_note) VALUES
  ('first_game', 'off', 'The first game free or half price (_launch_07): on or off.'),
  ('first_game_free', '200', 'Coins for a new player a friend invited.'),
  ('first_game_half', '100', 'Coins for a new player who came alone.'),
  ('first_game_days', '3', 'Days to use it.'),
  ('first_game_daily', '30', 'New players it is given to in a day (Lagos time).')
ON CONFLICT (config_key) DO NOTHING;

-- Same shape as MINI, two sevenths of the price; the prizes are covered by the entries for every size from 6 to 1000.
INSERT INTO challenge_table (challenge_visible, challenge_min_participants, challenge_points, challenge_price, challenge_top_share, challenge_mid_share,
  challenge_bot_share, challenge_development_charge, challenge_question_count, challenge_waiting_time, challenge_extended_time, challenge_starting_time,
  challenge_max_participants, challenge_identity, challenge_rank, game_mode_id, challenge_role_share, challenge_creator_share, challenge_reviewer_share, challenge_overhead_time)
SELECT false, 6, 2000, 200, 400, 345, 285, challenge_development_charge, challenge_question_count, challenge_waiting_time, challenge_extended_time, challenge_starting_time,
  challenge_max_participants, '{"en":"STARTER","fr":"STARTER"}', (SELECT min(challenge_rank) - 1 FROM challenge_table), game_mode_id, challenge_role_share, 1, 1, challenge_overhead_time
  FROM challenge_table WHERE challenge_identity->>'en' = 'MINI' AND NOT EXISTS (SELECT 1 FROM challenge_table WHERE challenge_identity->>'en' = 'STARTER') LIMIT 1;

CREATE TABLE IF NOT EXISTS public.first_game_table (
  users_id uuid PRIMARY KEY REFERENCES users_table(users_id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('free', 'half')),
  amount numeric NOT NULL CHECK (amount > 0),
  redeem_code_id uuid,
  phone text, ip text, user_agent text,
  claimed_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS first_game_claimed_idx ON public.first_game_table (claimed_at);
CREATE INDEX IF NOT EXISTS first_game_phone_idx ON public.first_game_table (phone);
ALTER TABLE public.first_game_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.first_game_table FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._first_game_on() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT coalesce((SELECT lower(config_value) = 'on' FROM platform_config_table WHERE config_key = 'first_game'), false) $f$;

-- What this person may have: free, half, or a reason there is nothing.
CREATE OR REPLACE FUNCTION public._first_game_offer(p_user uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'extensions', 'personal' AS $f$
DECLARE u record; s record; v_kind text; v_amount numeric; v_pot numeric;
        c jsonb := (SELECT jsonb_object_agg(config_key, config_value) FROM platform_config_table WHERE config_key LIKE 'first_game%');
BEGIN
  IF p_user IS NULL OR NOT _first_game_on() THEN RETURN jsonb_build_object('status', 'First.none'); END IF;
  SELECT users_id, users_referred_id, nullif(regexp_replace(coalesce(users_phone, ''), '\D', '', 'g'), '') AS phone INTO u FROM users_table WHERE users_id = p_user;
  -- Not for guests, under 18s (paid games are for adults), anyone who had it, or anyone who has already played a paid game.
  IF u.users_id IS NULL OR NOT _share_is_adult(p_user) OR EXISTS (SELECT 1 FROM first_game_table WHERE users_id = p_user)
     OR EXISTS (SELECT 1 FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id JOIN challenge_table ch ON ch.challenge_id = p.challenge_id
                 WHERE m.users_id = p_user AND ch.challenge_price > 0) THEN
    RETURN jsonb_build_object('status', 'First.none');
  END IF;
  IF u.phone IS NULL THEN RETURN jsonb_build_object('status', 'First.phone_needed'); END IF;
  IF EXISTS (SELECT 1 FROM first_game_table f WHERE f.phone = u.phone) THEN RETURN jsonb_build_object('status', 'First.none'); END IF;
  v_kind := CASE WHEN u.users_referred_id IS NOT NULL AND u.users_referred_id <> p_user THEN 'free' ELSE 'half' END;
  -- The same phone or computer as someone who had it in the last 30 days: half, never free, so a second account must pay its way.
  IF v_kind = 'free' THEN
    SELECT host(x.ip)::text AS ip, x.user_agent INTO s FROM auth.sessions x WHERE x.id = nullif(auth.jwt()->>'session_id', '')::uuid AND x.user_id = p_user;
    IF EXISTS (SELECT 1 FROM first_game_table f WHERE f.claimed_at > now() - interval '30 days' AND f.ip = s.ip AND f.user_agent = s.user_agent) THEN v_kind := 'half'; END IF;
  END IF;
  v_amount := (c->>('first_game_' || v_kind))::numeric;
  SELECT balance INTO v_pot FROM credit_pot_table WHERE pot = 'promo';
  IF coalesce(v_pot, 0) < v_amount
     OR (SELECT count(*) FROM first_game_table WHERE claimed_at >= date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos') >= (c->>'first_game_daily')::int THEN
    RETURN jsonb_build_object('status', 'First.later');
  END IF;
  RETURN jsonb_build_object('status', 'First.ok', 'kind', v_kind, 'amount', v_amount, 'days', (c->>'first_game_days')::int);
END $f$;

CREATE OR REPLACE FUNCTION public.first_game_offer() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT CASE WHEN is_guest() THEN '{"status":"First.none"}'::jsonb ELSE _first_game_offer(auth.uid()) END $f$;

CREATE OR REPLACE FUNCTION public.first_game_claim() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'extensions', 'personal' AS $f$
DECLARE v_user uuid := auth.uid(); o jsonb; v_code jsonb; v_exp timestamptz;
BEGIN
  IF v_user IS NULL OR is_guest() THEN RETURN jsonb_build_object('status', 'First.none'); END IF;
  -- One at a time, so the daily number and "one each" hold when many claim together.
  PERFORM pg_advisory_xact_lock(hashtext('first_game'));
  o := _first_game_offer(v_user);
  IF o->>'status' <> 'First.ok' THEN RETURN o; END IF;
  v_exp := now() + (o->>'days')::int * interval '1 day';
  v_code := _play_credit(v_user, (o->>'amount')::numeric, 'FIRST GAME', v_exp, 'FIRST');
  IF v_code IS NULL THEN RETURN jsonb_build_object('status', 'First.later'); END IF;
  INSERT INTO first_game_table (users_id, kind, amount, redeem_code_id, phone, ip, user_agent)
  SELECT v_user, o->>'kind', (o->>'amount')::numeric, (v_code->>'redeem_code_id')::uuid, regexp_replace(u.users_phone, '\D', '', 'g'), host(x.ip)::text, x.user_agent
    FROM users_table u LEFT JOIN auth.sessions x ON x.id = nullif(auth.jwt()->>'session_id', '')::uuid AND x.user_id = v_user WHERE u.users_id = v_user;
  RETURN o || jsonb_build_object('status', 'First.given', 'expires', v_exp);
END $f$;

-- Is it working? Counts people who had it at least 14 days ago; the model's break-even points are in ACADEMIX_PLAN X.3.
CREATE OR REPLACE FUNCTION public.first_game_report() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'extensions', 'personal' AS $f$
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT _is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'First.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'First.ok', 'given', (SELECT count(*) FROM first_game_table), 'pot', (SELECT balance FROM credit_pot_table WHERE pot = 'promo'),
    'groups', (SELECT coalesce(jsonb_object_agg(kind, j), '{}') FROM (
      SELECT f.kind, jsonb_build_object('people', count(*), 'played', count(*) FILTER (WHERE x.games > 0), 'paid_themselves', count(*) FILTER (WHERE x.own > 0),
               'paid_percent', round(100.0 * count(*) FILTER (WHERE x.own > 0) / nullif(count(*) FILTER (WHERE x.games > 0), 0))) AS j
        FROM first_game_table f CROSS JOIN LATERAL (
          SELECT count(*) AS games, count(*) FILTER (WHERE m.transaction_id IS NOT NULL AND (f.kind = 'free' OR m.redeemable_id IS NULL)) AS own
            FROM pools_members_table m JOIN pools_table p ON p.pools_id = m.pools_id AND p.pools_paid_at IS NOT NULL WHERE m.users_id = f.users_id) x
       WHERE f.claimed_at < now() - interval '14 days' GROUP BY f.kind) g));
END $f$;

CREATE OR REPLACE FUNCTION public._invite_rules() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $f$
  SELECT jsonb_build_object(
    'share', 0.15,            -- of a friend's part of a paid pool's platform charge, for as long as they play
    'first_quiz_each', CASE WHEN public._first_game_on() THEN 100 ELSE 50 END,   -- to the inviter
    'first_quiz_friend', CASE WHEN public._first_game_on() THEN 0 ELSE 50 END,   -- the friend had the first game free instead
    'deposit_rate', 0.10, 'deposit_cap', 300, 'credit_days', 7) $f$;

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
  v_friend numeric := coalesce((public._invite_rules()->>'first_quiz_friend')::numeric, (public._invite_rules()->>'first_quiz_each')::numeric);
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
       AND NOT EXISTS (SELECT 1 FROM pools_members_table x WHERE x.pools_id = p_pool_id AND x.users_id = r.inviter)
       -- _launch_07: with the first game free, the first quiz that counts is one the friend put their own coins into.
       AND (NOT public._first_game_on() OR EXISTS (SELECT 1 FROM pools_members_table o WHERE o.pools_id = p_pool_id AND o.users_id = r.friend AND o.transaction_id IS NOT NULL)) THEN
      IF v_friend > 0 THEN
        code := public._invite_credit(r.friend, v_friend, 'WELCOME', v_exp);
        INSERT INTO invite_bonus_table (friend, kind, beneficiary, amount, redeem_code_id)
        VALUES (r.friend, 'first_quiz', r.friend, v_friend, (code->>'redeem_code_id')::uuid);
      END IF;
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

REVOKE ALL ON FUNCTION public._first_game_on(), public._first_game_offer(uuid), public.first_game_offer(), public.first_game_claim(), public.first_game_report() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.first_game_offer(), public.first_game_claim(), public.first_game_report() TO authenticated, service_role;
COMMIT;
