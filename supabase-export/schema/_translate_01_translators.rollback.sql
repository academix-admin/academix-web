-- Back to before _translate_01. What was approved stays in the content (it is ordinary content by then).
BEGIN;
CREATE OR REPLACE FUNCTION public.get_accepted_questions(p_user_id uuid, p_topic_id uuid, p_locale text, p_country text, p_age text, p_gender text, p_status text DEFAULT 'Approval.approved'::text, p_visible boolean DEFAULT true, p_tracker_status text DEFAULT 'Question.completed'::text)
 RETURNS SETOF questions_table
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    RETURN QUERY
    SELECT qt.*
    FROM questions_table qt
 
    -- Materialize all translate()/decontrol() calls once per row
    -- using LATERAL. Each fires exactly once regardless of how many
    -- conditions reference the result.
    CROSS JOIN LATERAL (
        SELECT translation AS identity_translation
        FROM translate(qt.questions_identity, p_locale)
    ) tr_identity
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS creator_id
        FROM translate(qt.questions_created_by, p_locale)
    ) tr_creator
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS reviewer_id
        FROM translate(qt.questions_reviewed_by, p_locale)
    ) tr_reviewer
    CROSS JOIN LATERAL (
        SELECT translation AS status_translation
        FROM translate(qt.approval_status, p_locale)
    ) tr_status
    CROSS JOIN LATERAL (
        SELECT value AS lang_ok
        FROM decontrol(qt.language_control, p_locale, p_locale)
    ) dc_lang
    CROSS JOIN LATERAL (
        SELECT value AS country_ok
        FROM decontrol(qt.country_control, p_country, p_locale)
    ) dc_country
    CROSS JOIN LATERAL (
        SELECT value AS gender_ok
        FROM decontrol(qt.gender_control, p_gender, p_locale)
    ) dc_gender
    CROSS JOIN LATERAL (
        SELECT value AS age_ok
        FROM decontrol(qt.age_control, p_age, p_locale)
    ) dc_age
 
    WHERE
        -- Index-friendly filter first — eliminates most rows before
        -- the lateral joins even execute for those rows.
        qt.topics_id       = p_topic_id
        AND qt.questions_visible = p_visible
        -- _quiz_04p: a practice question never goes into a paid game.
        AND qt.questions_bank = 'paid'
        -- _trust_02: not while paused by reports, never once pulled.
        AND qt.questions_suspended_at IS NULL
        AND qt.questions_pulled_at IS NULL
 
        -- Now filter on the pre-materialized values
        AND tr_identity.identity_translation IS NOT NULL
        AND tr_creator.creator_id  <> p_user_id
        AND tr_reviewer.reviewer_id <> p_user_id
        AND dc_lang.lang_ok       = true
        AND dc_country.country_ok = true
        AND dc_gender.gender_ok   = true
        AND dc_age.age_ok         = true
        AND tr_status.status_translation = p_status
 
        -- Tracker exclusion: user has not already completed this question
        AND NOT EXISTS (
            SELECT 1
            FROM question_tracker_table qtt
            JOIN pools_question_table pqt
                ON pqt.pools_question_id = qtt.pools_question_id
            WHERE pqt.questions_id                          = qt.questions_id
              AND qtt.users_id                              = p_user_id
              AND qtt.question_tracker_question_status      = p_tracker_status
        );
END;
$function$;

CREATE OR REPLACE FUNCTION public.prepare_pools_questions(p_pool_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    question_count     INT;
    total_users        INT;
    selected_questions UUID[];
    fallback_questions UUID[];
    fair_question_ids  UUID[];  -- tracks which questions_ids were selected as fair
                                -- so fallback can exclude them without a CTE reference
BEGIN
    -- ── Lock the pool row first ───────────────────────────────────────────────
    -- Prevents two concurrent update_pool_status invocations from running
    -- prepare_pools_questions simultaneously and producing conflicting deletes.
    PERFORM 1 FROM pools_table WHERE pools_id = p_pool_id FOR UPDATE;

    -- ── Step 1: Get required question count ───────────────────────────────────
    SELECT COALESCE(ct.challenge_question_count, 0)
    INTO question_count
    FROM pools_table pt
    LEFT JOIN challenge_table ct ON ct.challenge_id = pt.challenge_id
    WHERE pt.pools_id = p_pool_id;

    IF question_count <= 0 THEN
        RAISE WARNING 'prepare_pools_questions: question_count is 0 for pool %', p_pool_id;
        RETURN FALSE;
    END IF;

    -- ── Step 2: Get total distinct users who contributed questions ────────────
    SELECT COUNT(DISTINCT users_id)
    INTO total_users
    FROM pools_question_table
    WHERE pools_id = p_pool_id;

    IF total_users = 0 THEN
        RAISE WARNING 'prepare_pools_questions: no user contributions found for pool %', p_pool_id;
        RETURN FALSE;
    END IF;

    -- ── Step 3: Select fair questions (seen by >= 40% of users) ──────────────
    -- DISTINCT ON (questions_id) picks one pools_question_id per unique
    -- question. ORDER BY questions_id, RANDOM() is intentional — it
    -- randomises which specific row is kept when multiple users submitted
    -- the same question, giving variety in whose version is used.
    WITH user_contributions AS (
        SELECT
            questions_id,
            COUNT(DISTINCT users_id) AS contrib_count
        FROM pools_question_table
        WHERE pools_id = p_pool_id
        GROUP BY questions_id
    ),
    fair_candidates AS (
        SELECT DISTINCT ON (pqt.questions_id)
            pqt.questions_id,
            pqt.pools_question_id
        FROM pools_question_table pqt
        JOIN user_contributions uc ON uc.questions_id = pqt.questions_id
        WHERE pqt.pools_id = p_pool_id
          AND uc.contrib_count >= GREATEST(1, total_users * 0.4)
        ORDER BY pqt.questions_id, RANDOM()
    )
    SELECT
        ARRAY_AGG(pools_question_id ORDER BY RANDOM()),  -- final shuffle
        ARRAY_AGG(questions_id)                           -- track which q_ids used
    INTO selected_questions, fair_question_ids
    FROM (
        SELECT pools_question_id, questions_id
        FROM fair_candidates
        LIMIT question_count
    ) sub;

    -- ── Step 4: Fallback — fill remaining slots with any other questions ──────
    -- Only runs if fair questions were insufficient.
    -- Uses fair_question_ids (a plain variable) to exclude already-selected
    -- questions — avoids the CTE-out-of-scope bug where referencing
    -- fair_questions in a separate SQL statement throws "relation does not exist".
    IF COALESCE(array_length(selected_questions, 1), 0) < question_count THEN

        WITH fallback_candidates AS (
            SELECT DISTINCT ON (pqt.questions_id)
                pqt.questions_id,
                pqt.pools_question_id
            FROM pools_question_table pqt
            WHERE pqt.pools_id = p_pool_id
              -- Exclude questions already selected as fair.
              -- = ANY() is safe with NULLs; NOT IN() is not.
              AND NOT (pqt.questions_id = ANY(COALESCE(fair_question_ids, '{}')))
            ORDER BY pqt.questions_id, RANDOM()
        )
        SELECT ARRAY_AGG(pools_question_id ORDER BY RANDOM())
        INTO fallback_questions
        FROM (
            SELECT pools_question_id
            FROM fallback_candidates
            LIMIT question_count - COALESCE(array_length(selected_questions, 1), 0)
        ) sub;

        -- Merge fair + fallback and trim to exact size
        selected_questions := (
            SELECT ARRAY(
                SELECT q
                FROM UNNEST(
                    COALESCE(selected_questions, '{}') ||
                    COALESCE(fallback_questions,  '{}')
                ) AS q
                WHERE q IS NOT NULL   -- guard against NULL elements in concat
                LIMIT question_count
            )
        );

    END IF;

    -- ── Step 5: Final check and cleanup ──────────────────────────────────────
    IF COALESCE(array_length(selected_questions, 1), 0) < question_count THEN
        RAISE WARNING 'prepare_pools_questions: only found % of % questions for pool %',
            COALESCE(array_length(selected_questions, 1), 0), question_count, p_pool_id;
        RETURN FALSE;
    END IF;

    -- Delete all rows not in the selected set.
    -- Uses = ANY() instead of NOT IN() — safe when selected_questions
    -- contains NULLs (ANY handles them correctly, NOT IN does not).
    DELETE FROM pools_question_table
    WHERE pools_id          = p_pool_id
      AND NOT (pools_question_id = ANY(selected_questions));

    RETURN TRUE;

EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'prepare_pools_questions error for pool %: %', p_pool_id, SQLERRM;
    RETURN FALSE;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_role_dashboard(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id            uuid;
  v_level              int;
  v_checker            text;
  v_can_contribute     boolean;
  v_can_create_private boolean;
  v_can_review         boolean;
  v_cats               int := 0;
  v_topics             int := 0;
  v_questions          int := 0;
  v_pending            int := 0;
  v_approved           int := 0;
  v_review_queue       int := 0;
  v_reviewed           int := 0;
BEGIN
  -- [gate] server-authoritative identity (never client-sent), via gate_check.
  SELECT users_id INTO v_user_id FROM public.gate_check(NULL, p_locale);
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING errcode = '28000';
  END IF;

  SELECT rt.roles_level,
         rt.roles_checker,
         COALESCE(rt.roles_level >= 2, false),
         COALESCE(rt.roles_is_personal_entry, false),
         COALESCE(rt.roles_checker IN ('Roles.reviewer', 'Roles.academix_reviewer'), false)
    INTO v_level, v_checker, v_can_contribute, v_can_create_private, v_can_review
  FROM users_table ut
  JOIN roles_table rt ON rt.roles_id = ut.roles_id
  WHERE ut.users_id = v_user_id;

  -- authored counts (my uuid is a value in the *_created_by jsonb, any language key)
  SELECT COUNT(*) INTO v_cats FROM topic_category_table t
    WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_created_by) je WHERE je.value = v_user_id::text);
  SELECT COUNT(*) INTO v_topics FROM topics_table t
    WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) je WHERE je.value = v_user_id::text);
  SELECT COUNT(*) INTO v_questions FROM questions_table t
    WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_created_by) je WHERE je.value = v_user_id::text);

  -- pending / approved across my authored content (approval is a canonical Approval.* enum)
  SELECT
    COUNT(*) FILTER (WHERE approv IN ('Approval.open', 'Approval.reserved', 'Approval.evaluate')),
    COUNT(*) FILTER (WHERE approv = 'Approval.approved')
  INTO v_pending, v_approved
  FROM (
    SELECT (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1) AS approv
      FROM topic_category_table t
      WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_created_by) je WHERE je.value = v_user_id::text)
    UNION ALL
    SELECT (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1)
      FROM topics_table t
      WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) je WHERE je.value = v_user_id::text)
    UNION ALL
    SELECT (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1)
      FROM questions_table t
      WHERE EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_created_by) je WHERE je.value = v_user_id::text)
  ) mine;

  -- reviewer stats: queue = content awaiting review I did NOT author; reviewed = content I reviewed
  IF v_can_review THEN
    SELECT
      COUNT(*) FILTER (WHERE approv IN ('Approval.open', 'Approval.reserved', 'Approval.evaluate') AND NOT mine),
      COUNT(*) FILTER (WHERE reviewed_me)
    INTO v_review_queue, v_reviewed
    FROM (
      SELECT
        (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1) AS approv,
        EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_created_by) je WHERE je.value = v_user_id::text) AS mine,
        EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_reviewed_by) je WHERE je.value = v_user_id::text) AS reviewed_me
        FROM topic_category_table t
      UNION ALL
      SELECT
        (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1),
        EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) je WHERE je.value = v_user_id::text),
        EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_reviewed_by) je WHERE je.value = v_user_id::text)
        FROM topics_table t
      UNION ALL
      SELECT
        (SELECT je.value FROM jsonb_each_text(t.approval_status) je LIMIT 1),
        EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_created_by) je WHERE je.value = v_user_id::text),
        EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_reviewed_by) je WHERE je.value = v_user_id::text)
        FROM questions_table t
    ) allc;
  END IF;

  RETURN jsonb_build_object(
    'roles_level',              v_level,
    'roles_checker',            v_checker,
    'roles_can_contribute',     v_can_contribute,
    'roles_can_create_private', v_can_create_private,
    'roles_can_review',         v_can_review,
    'categories_authored',      v_cats,
    'topics_authored',          v_topics,
    'questions_authored',       v_questions,
    'content_authored',         v_cats + v_topics + v_questions,
    'pending_approval',         v_pending,
    'approved',                 v_approved,
    'review_queue',             v_review_queue,
    'reviewed',                 v_reviewed
  );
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
CREATE OR REPLACE FUNCTION public.get_my_earnings(p_weeks integer DEFAULT 12)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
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
ALTER TABLE public.contributor_earning_table DROP COLUMN IF EXISTS translator_amount, DROP COLUMN IF EXISTS writer_amount;
DROP FUNCTION IF EXISTS public._question_writer(uuid, jsonb, text);
DROP FUNCTION IF EXISTS public.translate_home(text);
DROP FUNCTION IF EXISTS public.translate_set_from(text);
DROP FUNCTION IF EXISTS public.translate_next(uuid);
DROP FUNCTION IF EXISTS public.translate_fix(uuid);
DROP FUNCTION IF EXISTS public.translate_save(uuid, jsonb);
DROP FUNCTION IF EXISTS public.translate_check_next(uuid);
DROP FUNCTION IF EXISTS public.translate_decide(uuid, boolean, text);
DROP FUNCTION IF EXISTS public._translation_checker();
DROP FUNCTION IF EXISTS public._translation_card(uuid);
DROP FUNCTION IF EXISTS public._translation_open(text, uuid, text, text);
DROP FUNCTION IF EXISTS public._translation_source(text, uuid, text);
DROP FUNCTION IF EXISTS public._translator_proven(uuid);
DROP FUNCTION IF EXISTS public._translator();
DROP FUNCTION IF EXISTS public._questions_seen(uuid[], uuid);
DROP FUNCTION IF EXISTS public._my_language(uuid);
DROP FUNCTION IF EXISTS public._translate_cfg(text, integer);
DROP FUNCTION IF EXISTS public._control_into(jsonb, text, text);
DROP FUNCTION IF EXISTS public._topic_games_roll();
DELETE FROM cron.job WHERE jobname = 'topic-games';
DROP INDEX IF EXISTS public.topic_count_games;
ALTER TABLE public.topic_count_table DROP COLUMN IF EXISTS games;
DELETE FROM public.platform_config_table WHERE config_key IN ('translate_prove', 'translate_daily', 'translate_writer_share');
DROP TABLE IF EXISTS public.content_translation_table;
DROP TABLE IF EXISTS public.content_translator_table;
COMMIT;
