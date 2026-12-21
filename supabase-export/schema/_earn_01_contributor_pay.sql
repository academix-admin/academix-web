-- _earn_01: exact income by source, and what each contributor's work is doing (owner, 21 Dec 2026:
-- "fix the core, then build"). Apply with the owner's OK.
--   - contributor_earning_table: every contributor payment pay_pool_quiz makes, with the creator and
--     reviewer split, from now on (no back-fill: see below).
--   - pay_pool_quiz checks "already paid" against that table. Before, it summed every participation
--     payment in the pool, so a creator who also won a prize in it lost that much of their share.
--   - get_my_earnings and get_my_work: the reads behind the earnings and work page (Part VIII 11.3).
-- Rollback: _earn_01_contributor_pay.rollback.sql.
BEGIN;

CREATE TABLE public.contributor_earning_table (
  contributor_earning_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pools_id        uuid NOT NULL REFERENCES public.pools_table (pools_id),
  users_id        uuid NOT NULL REFERENCES public.users_table (users_id),
  amount          numeric NOT NULL CHECK (amount > 0),
  creator_amount  numeric,          -- what was due as creator / as reviewer (null for back-filled rows)
  reviewer_amount numeric,
  transaction_id  uuid,
  backfilled      boolean NOT NULL DEFAULT false,
  created         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX contributor_earning_user_idx ON public.contributor_earning_table (users_id, created DESC);
CREATE INDEX contributor_earning_pool_idx ON public.contributor_earning_table (pools_id, users_id);
ALTER TABLE public.contributor_earning_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.contributor_earning_table FROM anon, authenticated;

-- No back-fill: past participation payments to people who didn't play a pool are not clean contributor
-- pay (a dry run found 198 such payments in one pool whose contributors were due 24 in all), so exact
-- contributor income starts with this change. Prizes keep their full history (pools_members_paid_amount).

-- What the caller has earned, by source: questions they made or checked, prizes, and invites. Totals,
-- this month, the last p_weeks weeks (oldest first, for a chart) and the latest payments.
CREATE OR REPLACE FUNCTION public.get_my_earnings(p_weeks integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE plpgsql STABLE
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_weeks int := greatest(4, least(coalesce(p_weeks, 12), 52));
  v_out jsonb;
BEGIN
  WITH src AS (
    SELECT 'questions'::text AS source, c.amount, c.created AS at, c.pools_id
      FROM public.contributor_earning_table c WHERE c.users_id = v_me
    UNION ALL
    SELECT 'prizes', m.pools_members_paid_amount, coalesce(nullif(p.pools_completed_at, '')::timestamptz, m.pools_members_created_at::timestamptz), m.pools_id
      FROM public.pools_members_table m JOIN public.pools_table p ON p.pools_id = m.pools_id
     WHERE m.users_id = v_me AND coalesce(m.pools_members_paid_amount, 0) > 0
    UNION ALL
    SELECT 'invites', e.amount, e.created, e.pools_id
      FROM public.invite_earning_table e WHERE e.inviter = v_me
  ),
  weeks AS (
    SELECT generate_series(date_trunc('week', now()) - (v_weeks - 1) * interval '1 week', date_trunc('week', now()), interval '1 week') AS wk
  )
  SELECT jsonb_build_object(
    'total', (SELECT round(coalesce(sum(amount), 0), 2) FROM src),
    'month', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE at >= date_trunc('month', now())),
    'by_source', jsonb_build_object(
      'questions', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'questions'),
      'prizes',    (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'prizes'),
      'invites',   (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'invites')),
    'weekly', (SELECT jsonb_agg(jsonb_build_object(
                 'week', to_char(w.wk, 'YYYY-MM-DD'),
                 'questions', (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'questions' AND at >= w.wk AND at < w.wk + interval '1 week'),
                 'prizes',    (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'prizes' AND at >= w.wk AND at < w.wk + interval '1 week'),
                 'invites',   (SELECT round(coalesce(sum(amount), 0), 2) FROM src WHERE source = 'invites' AND at >= w.wk AND at < w.wk + interval '1 week'))
               ORDER BY w.wk) FROM weeks w),
    'latest', (SELECT coalesce(jsonb_agg(jsonb_build_object('source', source, 'amount', round(amount, 2), 'at', at, 'pools_id', pools_id) ORDER BY at DESC), '[]'::jsonb)
                 FROM (SELECT * FROM src ORDER BY at DESC LIMIT 10) l))
  INTO v_out;
  RETURN v_out;
END;
$function$;

-- How the caller's questions are doing: counts by state, how often they were played and answered
-- right, and the most played ones.
CREATE OR REPLACE FUNCTION public.get_my_work()
 RETURNS jsonb
 LANGUAGE plpgsql STABLE
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_me uuid := public._friends_account();
  v_out jsonb;
BEGIN
  WITH mine AS (
    SELECT q.questions_id, q.questions_identity,
           (SELECT je.value FROM jsonb_each_text(q.approval_status) je LIMIT 1) AS approval,
           EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_created_by) je WHERE je.value = v_me::text) AS made,
           EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_reviewed_by) je WHERE je.value = v_me::text) AS checked
      FROM public.questions_table q
     WHERE EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_created_by) je WHERE je.value = v_me::text)
        OR EXISTS (SELECT 1 FROM jsonb_each_text(q.questions_reviewed_by) je WHERE je.value = v_me::text)
  ),
  played AS (
    SELECT pq.questions_id, count(t.*) AS answers,
           count(t.*) FILTER (WHERE t.question_tracker_question_status = 'Question.completed') AS right_answers,
           count(DISTINCT pq.pools_id) AS pools
      FROM public.pools_question_table pq
      LEFT JOIN public.question_tracker_table t ON t.pools_question_id = pq.pools_question_id
     WHERE pq.questions_id IN (SELECT questions_id FROM mine)
     GROUP BY pq.questions_id
  )
  SELECT jsonb_build_object(
    'made',     (SELECT count(*) FROM mine WHERE made),
    'checked',  (SELECT count(*) FROM mine WHERE checked),
    'live',     (SELECT count(*) FROM mine WHERE made AND approval = 'Approval.approved'),
    'waiting',  (SELECT count(*) FROM mine WHERE made AND approval IN ('Approval.open', 'Approval.reserved', 'Approval.evaluate')),
    'sent_back',(SELECT count(*) FROM mine WHERE made AND approval NOT IN ('Approval.approved', 'Approval.open', 'Approval.reserved', 'Approval.evaluate')),
    'answers',  (SELECT coalesce(sum(answers), 0) FROM played),
    'right_rate', (SELECT CASE WHEN sum(answers) > 0 THEN round(sum(right_answers)::numeric / sum(answers), 3) END FROM played),
    'pools',    (SELECT coalesce(sum(pools), 0) FROM played),
    'top', (SELECT coalesce(jsonb_agg(jsonb_build_object(
               'questions_id', m.questions_id, 'text', m.questions_identity, 'answers', p.answers,
               'right_rate', CASE WHEN p.answers > 0 THEN round(p.right_answers::numeric / p.answers, 3) END,
               'pools', p.pools, 'made', m.made) ORDER BY p.answers DESC), '[]'::jsonb)
              FROM (SELECT * FROM played ORDER BY answers DESC LIMIT 5) p JOIN mine m ON m.questions_id = p.questions_id))
  INTO v_out;
  RETURN v_out;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_earnings(integer), public.get_my_work() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_earnings(integer), public.get_my_work() TO authenticated, service_role;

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
  contributors_paid   NUMERIC := 0;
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
        'creator'::TEXT AS assign
      FROM pools_question_table pqt
      JOIN pools_table pt ON pt.pools_id = pqt.pools_id
      JOIN questions_table qt ON qt.questions_id = pqt.questions_id
      WHERE pqt.pools_id = p_pool_id

      UNION ALL

      SELECT
        (SELECT (translation)::UUID
         FROM translate(qt.questions_reviewed_by, pt.pools_locale)) AS users_id,
        'reviewer'::TEXT AS assign
      FROM pools_question_table pqt
      JOIN pools_table pt ON pt.pools_id = pqt.pools_id
      JOIN questions_table qt ON qt.questions_id = pqt.questions_id
      WHERE pqt.pools_id = p_pool_id
    ),
    contributor_rows_with_role AS (
      SELECT
        cr.users_id,
        cr.assign,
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
        CASE crr.assign
          WHEN 'creator' THEN
            creator_share +
            CASE
              WHEN total_weights > 0 AND role_pool > 0
              THEN (
                COALESCE((revenue_role ->> crr.member_type)::NUMERIC, 0) / total_weights
              ) * role_pool / NULLIF(question_count, 0)
              ELSE 0
            END
          WHEN 'reviewer' THEN
            reviewer_share +
            CASE
              WHEN total_weights > 0 AND role_pool > 0
              THEN (
                COALESCE((revenue_role ->> crr.member_type)::NUMERIC, 0) / total_weights
              ) * role_pool / NULLIF(question_count, 0)
              ELSE 0
            END
          ELSE 0
        END AS row_amount
      FROM contributor_rows_with_role crr
    )
    SELECT
      users_id,
      COALESCE(SUM(row_amount), 0) AS total_due,
      -- _earn_01: the split, for the earnings page.
      COALESCE(SUM(row_amount) FILTER (WHERE assign = 'creator'), 0) AS creator_due,
      COALESCE(SUM(row_amount) FILTER (WHERE assign = 'reviewer'), 0) AS reviewer_due
    FROM contributor_amounts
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
      INSERT INTO contributor_earning_table (pools_id, users_id, amount, creator_amount, reviewer_amount, transaction_id)
      VALUES (p_pool_id, member_id, remaining_amount, member_record.creator_due, member_record.reviewer_due, t_id);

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

COMMIT;
