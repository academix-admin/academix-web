-- Prizes that are earned (owner, 28 Dec 2026): in games of many players the first hundred of a thousand won the same and the last won 1 coin.
-- Now every place wins more than the one under it, the first prize grows with every player, and the last always wins something back.
-- People whose questions are played earn a percent of what is kept, by role, instead of a weight that left most of it unpaid.
-- Only games made after this: whoever is already in one gets what they were promised. One against one keeps its prizes.
BEGIN;
ALTER TABLE public.challenge_table
  ADD COLUMN IF NOT EXISTS challenge_ladder numeric CHECK (challenge_ladder BETWEEN 0 AND 80),
  ADD COLUMN IF NOT EXISTS challenge_maker_percent jsonb,
  ADD COLUMN IF NOT EXISTS challenge_prizes_from timestamptz,
  ADD COLUMN IF NOT EXISTS challenge_prizes_before jsonb;   -- what the three prizes were, for the way back

-- What each place wins, first place first: a tenth of the entry for everyone, p_part percent of the prize money to the top (each place
-- half, a third, a quarter... of the first), and the rest shared by place. Rounded down, so it never pays more than came in.
CREATE OR REPLACE FUNCTION public._prize_ladder(p_players int, p_price numeric, p_part numeric, p_keep numeric)
 RETURNS TABLE (place int, amount numeric)
 LANGUAGE sql IMMUTABLE
 SET search_path TO ''
AS $function$
  WITH k AS (
    SELECT p_players * p_price * (1 - p_keep / 100) AS money, floor(p_price * 0.1) AS least, (SELECT sum(1.0 / i) FROM generate_series(1, p_players) i) AS steps
  )
  SELECT i, floor(k.least
      + (k.money * (1 - p_part / 100) - p_players * k.least) * (p_players - i + 1) / (p_players * (p_players + 1) / 2.0)
      + k.money * p_part / 100 / (i * k.steps))
  FROM k, generate_series(1, p_players) i
$function$;
REVOKE ALL ON FUNCTION public._prize_ladder(int, numeric, numeric, numeric) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.reward_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  pool_data           RECORD;
  members_size        INT;
  quiz_price          NUMERIC;
  top_price           NUMERIC;
  mid_price           NUMERIC;
  bot_price           NUMERIC;
  dev_charge_rate     NUMERIC;
  quiz_points         INT;
  mode_checker        TEXT;
  min_size            INT;

  v_part              NUMERIC;  -- _prizes_01: the top places' percent of the prize money; null: the prizes as they were
  dev_charge_list     JSONB := '{"6": 2.38, "7": 4.76, "8": 9.52, "9": 14.28}';

  dev_charge          NUMERIC;
  total_pool          NUMERIC;
  remaining_after_dev NUMERIC;
  total_paid          NUMERIC;
  remaining_for_rank  NUMERIC;
  rank_weight_total   NUMERIC;

  winners_size        INT;
  each_category       INT;
  top_start           INT;
  top_end             INT;
  mid_start           INT;
  mid_end             INT;
  bot_start           INT;
  bot_end             INT;
BEGIN

  -- ── [1] Lock pool row ─────────────────────────────────────────────────────
  SELECT * INTO pool_data
  FROM pools_table
  WHERE pools_id = p_pool_id
  FOR UPDATE;

  IF NOT FOUND THEN RETURN; END IF;

  -- ── [2] Guard: must be ranked and not yet rewarded ────────────────────────
  IF pool_data.pools_ranked_at IS NULL OR pool_data.pools_rewarded_at IS NOT NULL THEN
    RETURN;
  END IF;

  -- ── [3] Load challenge parameters ─────────────────────────────────────────
  SELECT
    ct.challenge_min_participants,
    ct.challenge_price,
    ct.challenge_top_share,
    ct.challenge_mid_share,
    ct.challenge_bot_share,
    ct.challenge_development_charge,
    ct.challenge_points,
    gmt.game_mode_checker,
    CASE WHEN pool_data.pools_created_at::timestamptz >= ct.challenge_prizes_from THEN ct.challenge_ladder END
  INTO
    min_size, quiz_price, top_price, mid_price, bot_price,
    dev_charge_rate, quiz_points, mode_checker, v_part
  FROM challenge_table ct
  LEFT JOIN game_mode_table gmt ON gmt.game_mode_id = ct.game_mode_id
  WHERE ct.challenge_id = pool_data.challenge_id;

  -- ── [4] Count members ─────────────────────────────────────────────────────
  SELECT COUNT(*) INTO members_size
  FROM pools_members_table
  WHERE pools_id = p_pool_id;

  IF members_size = 0 THEN RETURN; END IF;

  -- ── [5] Multiplayer ───────────────────────────────────────────────────────
  IF mode_checker <> 'GameMode.1v1' THEN
    -- _prizes_01: a small game keeps less, rising evenly, so one more player never makes the prizes smaller.
    IF v_part IS NOT NULL THEN dev_charge_list := '{"6": 10, "7": 13, "8": 16, "9": 18}'; END IF;

    -- ── [5a] Pool financials ─────────────────────────────────────────────────
    --
    --    dev_charge is ring-fenced for the platform and pay_pool_quiz.
    --    Players only ever receive from remaining_after_dev.
    --    Tiered dev charge for 6–9, flat rate for 10+.
    total_pool := members_size * quiz_price;

    dev_charge := total_pool * (
      COALESCE(
        (dev_charge_list->>(members_size::TEXT))::NUMERIC,
        dev_charge_rate
      ) / 100
    );

    remaining_after_dev := total_pool - dev_charge;

    -- ── [5b] Winner category boundaries ──────────────────────────────────────
    --
    --    winners_size scales with pool: at least 3, at most members_size.
    --    Each category gets ~1/3. Remainder adjustment ensures exact sum.
    winners_size := GREATEST(3, LEAST(
      CEIL((3.0 * members_size) / GREATEST(min_size, 10))::INT,
      members_size
    ));

    each_category := CEIL(winners_size / 3.0)::INT;

    top_end := each_category;
    mid_end := each_category * 2;
    bot_end := winners_size;

    CASE winners_size % 3
      WHEN 1 THEN top_end := top_end - 1; mid_end := mid_end - 1;
      WHEN 2 THEN top_end := top_end - 1;
      ELSE NULL;
    END CASE;

    top_start := 1;
    mid_start := top_end + 1;
    bot_start := mid_end + 1;

    -- ── [5c] Assign winner prizes and points ──────────────────────────────────
    UPDATE pools_members_table pmt
    SET
      pools_members_category = CASE
        WHEN pmt.pools_members_rank BETWEEN top_start AND top_end THEN 'Position.top'
        WHEN pmt.pools_members_rank BETWEEN mid_start AND mid_end THEN 'Position.mid'
        WHEN pmt.pools_members_rank BETWEEN bot_start AND bot_end THEN 'Position.bot'
      END,
      pools_members_price = CASE
        WHEN pmt.pools_members_rank BETWEEN top_start AND top_end THEN top_price
        WHEN pmt.pools_members_rank BETWEEN mid_start AND mid_end THEN mid_price
        WHEN pmt.pools_members_rank BETWEEN bot_start AND bot_end THEN bot_price
      END,
      pools_members_points = CASE WHEN EXISTS (
        SELECT 1 FROM question_tracker_table qtt
        JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
        WHERE pqt.pools_id = p_pool_id AND qtt.users_id = pmt.users_id
      )
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - (pmt.pools_members_rank - 1))::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id
      AND pmt.pools_members_rank BETWEEN top_start AND bot_end;

    -- ── [5d] Remaining after winner prizes ────────────────────────────────────
    SELECT COALESCE(SUM(pools_members_price), 0) INTO total_paid
    FROM pools_members_table
    WHERE pools_id = p_pool_id
      AND pools_members_rank BETWEEN top_start AND bot_end;

    remaining_for_rank := GREATEST(remaining_after_dev - total_paid, 0);

    -- ── [5e] Rank weight total ────────────────────────────────────────────────
    --
    --    Weight = members_size − rank + 1.
    --    Higher-ranked members receive a proportionally larger share.
    SELECT COALESCE(SUM(members_size - pools_members_rank + 1), 0)
    INTO rank_weight_total
    FROM pools_members_table
    WHERE pools_id = p_pool_id
      AND pools_members_rank > bot_end;

    -- ── [5f] Assign rank prizes and points ────────────────────────────────────
    --
    --    Each rank member's prize = their weight / total_weight × remaining_for_rank.
    --    Σ(weight/total_weight) = 1 so total rank prizes = remaining_for_rank exactly.
    UPDATE pools_members_table pmt
    SET
      pools_members_category = 'Position.rank',
      pools_members_price    = CASE
        WHEN rank_weight_total > 0
        THEN GREATEST(0,
          (remaining_for_rank * (members_size - pmt.pools_members_rank + 1))
          / rank_weight_total
        )
        ELSE 0
      END,
      pools_members_points = CASE WHEN EXISTS (
        SELECT 1 FROM question_tracker_table qtt
        JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
        WHERE pqt.pools_id = p_pool_id AND qtt.users_id = pmt.users_id
      )
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - pmt.pools_members_rank + 1)::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id
      AND pmt.pools_members_rank > bot_end;

    -- ── [5g] _prizes_01: the ladder. Every place wins more than the one under it, and the first grows with every player. ──
    IF v_part IS NOT NULL THEN
      UPDATE pools_members_table pmt
      SET pools_members_price = l.amount
      FROM public._prize_ladder(members_size, quiz_price, v_part, dev_charge * 100 / total_pool) l
      WHERE pmt.pools_id = p_pool_id AND pmt.pools_members_rank = l.place;
    END IF;

  -- ── [6] 1v1 ───────────────────────────────────────────────────────────────
  --
  --    The remainder after top + mid IS the dev_charge — goes entirely to
  --    platform / pay_pool_quiz contributors. Players receive exactly
  --    top_price (winner) and mid_price (loser). No rank members in 1v1.
  ELSE

    total_pool := quiz_price * 2;
    dev_charge := total_pool - (top_price + mid_price);

    UPDATE pools_members_table pmt
    SET
      pools_members_category = CASE
        WHEN pmt.pools_members_rank = 1 THEN 'Position.top'
        ELSE                                 'Position.mid'
      END,
      pools_members_price = CASE
        WHEN pmt.pools_members_rank = 1 THEN top_price
        ELSE                                 mid_price
      END,
      pools_members_points = CASE WHEN EXISTS (
        SELECT 1 FROM question_tracker_table qtt
        JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
        WHERE pqt.pools_id = p_pool_id AND qtt.users_id = pmt.users_id
      )
        -- _results_02: no points for a member who answered no question.
        THEN (
        (members_size - (pmt.pools_members_rank - 1))::NUMERIC / members_size
      ) * quiz_points
        ELSE 0
      END
    WHERE pmt.pools_id = p_pool_id;

  END IF;

  -- ── [7] Mark pool as rewarded + record pool financials ────────────────────
  --
  --    pools_total_amount and pools_dev_charge are set here because
  --    reward_pool_quiz is the only function that computes these values.
  --    complete_pool_quiz and pay_pool_quiz read them later to compute
  --    pools_platform_kept.
  UPDATE pools_table
  SET
    pools_rewarded_at  = clock_timestamp(),
    pools_total_amount = total_pool,
    pools_dev_charge   = dev_charge
  WHERE pools_id = p_pool_id;

END;
$function$;

CREATE OR REPLACE FUNCTION public.pay_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  member_record       RECORD;
  member_id           UUID;
  amount_due          NUMERIC := 0;
  already_paid_amount NUMERIC := 0;
  remaining_amount    NUMERIC := 0;
  creator_share       NUMERIC;
  reviewer_share      NUMERIC;
  winner_payout       NUMERIC;
  loser_payout        NUMERIC;
  dev_charge_rate     NUMERIC;
  dev_charge_amount   NUMERIC;
  entry_fee           NUMERIC;
  question_count      INTEGER;
  players_count       INTEGER;
  transaction_details JSONB;
  receiver_profile    JSONB;
  sender_profile      JSONB;
  t_id                UUID;
  response_status     TEXT;
  game_mode           TEXT;
  revenue_role        JSONB;
  transaction_id_text TEXT;
  total_pool          NUMERIC;
  base_shares_total   NUMERIC;
  role_pool           NUMERIC;
  total_weights       NUMERIC;
  pool_data           RECORD;
  role_key            TEXT;
  role_val            NUMERIC;
  maker_percent       JSONB;  -- _prizes_01: each role's percent of a question's part of what is kept; null: as it was
  contributors_paid   NUMERIC := 0;
  -- _translate_01: what the first writer keeps of the writer's share when a translation of theirs is played.
  writer_part         NUMERIC := LEAST(_translate_cfg('translate_writer_share', 20), 100) / 100.0;
BEGIN
  SELECT *
  INTO pool_data
  FROM pools_table
  WHERE pools_id = p_pool_id
  FOR UPDATE;

  IF pool_data.pools_completed_at IS NULL OR pool_data.pools_paid_at IS NOT NULL THEN
    RETURN;
  END IF;

  SELECT COUNT(*)
  INTO players_count
  FROM pools_members_table
  WHERE pools_id = p_pool_id;

  SELECT
    ct.challenge_creator_share::NUMERIC,
    ct.challenge_reviewer_share::NUMERIC,
    gmt.game_mode_checker,
    ct.challenge_role_share,
    ct.challenge_top_share::NUMERIC,
    ct.challenge_mid_share::NUMERIC,
    ct.challenge_development_charge::NUMERIC,
    ct.challenge_price::NUMERIC,
    COUNT(pqt.questions_id)
  INTO
    creator_share,
    reviewer_share,
    game_mode,
    revenue_role,
    winner_payout,
    loser_payout,
    dev_charge_rate,
    entry_fee,
    question_count
  FROM pools_table pt
  JOIN challenge_table ct ON ct.challenge_id = pt.challenge_id
  JOIN game_mode_table gmt ON gmt.game_mode_id = ct.game_mode_id
  LEFT JOIN pools_question_table pqt ON pqt.pools_id = pt.pools_id
  WHERE pt.pools_id = p_pool_id
  GROUP BY
    ct.challenge_creator_share,
    ct.challenge_reviewer_share,
    gmt.game_mode_checker,
    ct.challenge_role_share,
    ct.challenge_top_share,
    ct.challenge_mid_share,
    ct.challenge_development_charge,
    ct.challenge_price;

  IF game_mode = 'GameMode.1v1' THEN
    total_pool := entry_fee * 2;
    dev_charge_amount := total_pool - (winner_payout + loser_payout);
  ELSE
    total_pool := players_count * entry_fee;
    CASE
      WHEN players_count = 6 THEN dev_charge_amount := total_pool * 0.0238;
      WHEN players_count = 7 THEN dev_charge_amount := total_pool * 0.0476;
      WHEN players_count = 8 THEN dev_charge_amount := total_pool * 0.0952;
      WHEN players_count = 9 THEN dev_charge_amount := total_pool * 0.1428;
      ELSE dev_charge_amount := total_pool * (dev_charge_rate / 100);
    END CASE;
  END IF;

  SELECT ct.challenge_maker_percent INTO maker_percent FROM challenge_table ct
  WHERE ct.challenge_id = pool_data.challenge_id AND pool_data.pools_created_at::timestamptz >= ct.challenge_prizes_from;
  -- What was really kept when the prizes were set.
  IF maker_percent IS NOT NULL THEN dev_charge_amount := COALESCE(pool_data.pools_dev_charge, dev_charge_amount); END IF;

  base_shares_total := question_count * (creator_share + reviewer_share);
  role_pool := GREATEST(dev_charge_amount - base_shares_total, 0);

  total_weights := 0;
  FOR role_key, role_val IN
    SELECT key, (value::TEXT)::NUMERIC
    FROM jsonb_each(revenue_role)
  LOOP
    total_weights := total_weights + COALESCE(role_val, 0);
  END LOOP;

  RAISE NOTICE
    'Pool %: questions=%, players=%, mode=%, dev_charge=%, base_total=%, role_pool=%, total_weights=%',
    p_pool_id, question_count, players_count, game_mode,
    dev_charge_amount, base_shares_total, role_pool, total_weights;

  FOR member_record IN
    WITH contributor_rows AS (
      SELECT
        (SELECT (translation)::UUID
         FROM translate(qt.questions_created_by, pt.pools_locale)) AS users_id,
        'creator'::TEXT AS assign,
        _question_writer(qt.questions_id, qt.questions_created_by, pt.pools_locale) AS writer
      FROM pools_question_table pqt
      JOIN pools_table pt ON pt.pools_id = pqt.pools_id
      JOIN questions_table qt ON qt.questions_id = pqt.questions_id
      WHERE pqt.pools_id = p_pool_id

      UNION ALL

      SELECT
        (SELECT (translation)::UUID
         FROM translate(qt.questions_reviewed_by, pt.pools_locale)) AS users_id,
        'reviewer'::TEXT AS assign,
        NULL::UUID AS writer
      FROM pools_question_table pqt
      JOIN pools_table pt ON pt.pools_id = pqt.pools_id
      JOIN questions_table qt ON qt.questions_id = pqt.questions_id
      WHERE pqt.pools_id = p_pool_id
    ),
    contributor_rows_with_role AS (
      SELECT
        cr.users_id,
        cr.assign,
        cr.writer,
        (
          (get_user_fields(cr.users_id, ARRAY['roles_checker']))->'roles_tables'
        )->>'roles_levels' AS member_type
      FROM contributor_rows cr
      WHERE cr.users_id IS NOT NULL
    ),
    contributor_amounts AS (
      SELECT
        crr.users_id,
        crr.assign,
        crr.writer,
        CASE crr.assign
          WHEN 'creator' THEN
            creator_share +
            CASE
              WHEN maker_percent IS NOT NULL
              THEN COALESCE((maker_percent ->> crr.member_type)::NUMERIC, (maker_percent ->> 'Roles.creator')::NUMERIC, 0) / 100 * role_pool / NULLIF(question_count, 0)
              WHEN total_weights > 0 AND role_pool > 0
              THEN (
                COALESCE((revenue_role ->> crr.member_type)::NUMERIC, 0) / total_weights
              ) * role_pool / NULLIF(question_count, 0)
              ELSE 0
            END
          WHEN 'reviewer' THEN
            reviewer_share +
            CASE
              -- Checking one is paid two thirds of writing one.
              WHEN maker_percent IS NOT NULL
              THEN COALESCE((maker_percent ->> crr.member_type)::NUMERIC, (maker_percent ->> 'Roles.creator')::NUMERIC, 0) / 150 * role_pool / NULLIF(question_count, 0)
              WHEN total_weights > 0 AND role_pool > 0
              THEN (
                COALESCE((revenue_role ->> crr.member_type)::NUMERIC, 0) / total_weights
              ) * role_pool / NULLIF(question_count, 0)
              ELSE 0
            END
          ELSE 0
        END AS row_amount
      FROM contributor_rows_with_role crr
    ),
    -- _translate_01: a translation pays its translator and the question's first writer out of the one writer's
    -- share, so the total is the same as for a question played in its first language.
    split_rows AS (
      SELECT ca.users_id, ca.assign,
             CASE WHEN ca.writer IS NULL THEN ca.row_amount ELSE ca.row_amount * (1 - writer_part) END AS row_amount,
             CASE WHEN ca.writer IS NULL THEN 0 ELSE ca.row_amount * (1 - writer_part) END AS as_translator,
             0::NUMERIC AS as_writer
      FROM contributor_amounts ca
      UNION ALL
      SELECT ca.writer, ca.assign, ca.row_amount * writer_part, 0, ca.row_amount * writer_part
      FROM contributor_amounts ca
      WHERE ca.writer IS NOT NULL
    )
    SELECT
      users_id,
      COALESCE(SUM(as_translator), 0) AS translator_due,
      COALESCE(SUM(as_writer), 0) AS writer_due,
      COALESCE(SUM(row_amount), 0) AS total_due,
      -- _earn_01: the split, for the earnings page.
      COALESCE(SUM(row_amount) FILTER (WHERE assign = 'creator'), 0) AS creator_due,
      COALESCE(SUM(row_amount) FILTER (WHERE assign = 'reviewer'), 0) AS reviewer_due
    FROM split_rows
    GROUP BY users_id
  LOOP
    member_id := member_record.users_id;
    amount_due := member_record.total_due;

    IF member_id IS NULL OR amount_due <= 0 THEN
      CONTINUE;
    END IF;

    -- _earn_01: contributor pay already made for this pool, from its own record. It used to sum every
    -- participation payment in the pool, so a creator who also won a prize there lost that much.
    SELECT COALESCE(SUM(cet.amount), 0)
    INTO already_paid_amount
    FROM contributor_earning_table cet
    WHERE cet.pools_id = p_pool_id
      AND cet.users_id = member_id;

    remaining_amount := GREATEST(amount_due - already_paid_amount, 0);

    IF remaining_amount <= 0 THEN
      RAISE NOTICE 'Skipping member % — already fully paid for pool %', member_id, p_pool_id;
      contributors_paid := contributors_paid + already_paid_amount;
      CONTINUE;
    END IF;

    SELECT *
    INTO receiver_profile
    FROM create_or_get_academix_profile(member_id);

    SELECT *
    INTO sender_profile
    FROM create_or_get_wallet_profile(member_id, '', '', '', '');

    IF sender_profile IS NULL OR receiver_profile IS NULL THEN
      RAISE WARNING
        'Skipping %: missing profile (sender=%, receiver=%)',
        member_id,
        sender_profile IS NOT NULL,
        receiver_profile IS NOT NULL;
      contributors_paid := contributors_paid + already_paid_amount;
      CONTINUE;
    END IF;

    SELECT *
    INTO transaction_details
    FROM handle_user_payment(
      member_id,
      (sender_profile ->>'payment_profile_id')::UUID,
      (receiver_profile ->>'payment_profile_id')::UUID,
      remaining_amount,
      'TransactionType.participation',
      'en',
      '', '', '', ''
    );

    IF transaction_details IS NULL THEN
      RAISE WARNING 'handle_user_payment returned NULL for member %', member_id;
      contributors_paid := contributors_paid + already_paid_amount;
      CONTINUE;
    END IF;

    response_status := transaction_details ->>'status';
    transaction_id_text := transaction_details ->'transaction_details'->>'transaction_id';

    IF response_status = 'Payment.success' AND transaction_id_text IS NOT NULL THEN
      contributors_paid := contributors_paid + already_paid_amount + remaining_amount;
      t_id := transaction_id_text::UUID;
      INSERT INTO contributor_earning_table (pools_id, users_id, amount, creator_amount, reviewer_amount, translator_amount, writer_amount, transaction_id)
      VALUES (p_pool_id, member_id, remaining_amount, member_record.creator_due, member_record.reviewer_due, member_record.translator_due, member_record.writer_due, t_id);

      UPDATE transaction_table
      SET pools_id = p_pool_id
      WHERE transaction_id = t_id;
    ELSE
      RAISE WARNING
        'Payment failed for member %: status=%, tx_id=%',
        member_id, response_status, transaction_id_text;
      contributors_paid := contributors_paid + already_paid_amount;
    END IF;
  END LOOP;

  UPDATE pools_table
  SET
    pools_paid_at = clock_timestamp(),
    pools_contributors_paid = contributors_paid,
    pools_platform_kept = (
      ((pool_data.pools_total_amount - pool_data.pools_dev_charge) - pool_data.pools_members_paid)
      + (pool_data.pools_dev_charge - contributors_paid)
    )
  WHERE pools_id = pool_data.pools_id;

  RETURN;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fetch_payout_data(p_locale text, p_challenge_id uuid DEFAULT NULL::uuid)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
    RETURN QUERY 
    SELECT jsonb_build_object(
        'game_mode_id', gmt.game_mode_id ,
            'game_mode_identity', (SELECT translation FROM translate(gmt.game_mode_identity, p_locale)),
            'game_mode_checker', gmt.game_mode_checker,
            'challenge_options', (
                SELECT jsonb_agg(
                    jsonb_build_object(
                        'challenge_identity', (SELECT translation FROM translate(ct.challenge_identity, p_locale)),
                        'challenge_question_count', ct.challenge_question_count,
                        'challenge_price', ct.challenge_price,
                        'challenge_development_charge', ct.challenge_development_charge,
                        'challenge_creator_share', ct.challenge_creator_share,
                        'challenge_reviewer_share', ct.challenge_reviewer_share,
                        'challenge_role_share', ct.challenge_role_share,
                        'challenge_ladder', ct.challenge_ladder,
                        'challenge_maker_percent', ct.challenge_maker_percent,
                        'challenge_top_share', ct.challenge_top_share,
                        'challenge_mid_share', ct.challenge_mid_share,
                        'challenge_bot_share', ct.challenge_bot_share,
                        'challenge_min_participants', ct.challenge_min_participants,
                        'challenge_max_participants', ct.challenge_max_participants
                    )
                    ORDER BY ct.challenge_rank
                )
                FROM challenge_table ct
                WHERE ct.game_mode_id = gmt.game_mode_id
                    AND ct.challenge_visible = TRUE
                    AND (p_challenge_id IS NULL OR ct.challenge_id = p_challenge_id)
            )
        
    )
    FROM game_mode_table gmt
    WHERE EXISTS (
        SELECT 1 FROM challenge_table ct 
        WHERE ct.game_mode_id = gmt.game_mode_id 
            AND ct.challenge_visible = TRUE
            AND (p_challenge_id IS NULL OR ct.challenge_id = p_challenge_id)
    )
    ORDER BY gmt.game_mode_id;
END;
$function$;

UPDATE public.challenge_table SET challenge_prizes_from = clock_timestamp(),
  challenge_prizes_before = jsonb_build_object('top', challenge_top_share, 'mid', challenge_mid_share, 'bot', challenge_bot_share),
  challenge_maker_percent = '{"Roles.creator": 12, "Roles.translator": 12, "Roles.administrator": 12, "Roles.reviewer": 13, "Roles.academix_creator": 14, "Roles.academix_reviewer": 15, "Roles.parent": 16, "Roles.teacher": 17, "Roles.academic_institution": 18, "Roles.organization": 19, "Roles.celebrity": 20}';

-- The longer or dearer the game, the more of it goes to the top.
UPDATE public.challenge_table ct SET challenge_ladder = CASE
    WHEN ct.challenge_price >= 1400 THEN 75
    WHEN ct.challenge_price >= 1200 THEN CASE WHEN ct.challenge_question_count >= 20 THEN 55 ELSE 70 END
    WHEN ct.challenge_price >= 900 THEN CASE WHEN ct.challenge_question_count >= 20 THEN 35 ELSE 50 END
    ELSE 30 END
FROM public.game_mode_table g WHERE g.game_mode_id = ct.game_mode_id AND g.game_mode_checker <> 'GameMode.1v1';

-- The three prizes a list shows are the least they can be: the first three places of the smallest game there is.
DO $do$
DECLARE c record; z numeric[]; n int;
BEGIN
  FOR c IN SELECT * FROM public.challenge_table WHERE challenge_ladder IS NOT NULL LOOP
    n := greatest(c.challenge_min_participants, 3);
    SELECT array_agg(amount ORDER BY place) INTO z FROM public._prize_ladder(n, c.challenge_price::numeric, c.challenge_ladder, CASE n WHEN 6 THEN 10 WHEN 7 THEN 13 WHEN 8 THEN 16 WHEN 9 THEN 18 ELSE c.challenge_development_charge::numeric END);
    UPDATE public.challenge_table SET challenge_top_share = z[1], challenge_mid_share = z[2], challenge_bot_share = z[3] WHERE challenge_id = c.challenge_id;
  END LOOP;
END $do$;
COMMIT;
