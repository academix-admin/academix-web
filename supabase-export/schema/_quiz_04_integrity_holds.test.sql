-- _quiz_04 TEST (dry run).
BEGIN;

-- ── Prizes held for review ─────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.prize_hold_table (
  prize_hold_id  uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  pools_id       uuid        NOT NULL,
  users_id       uuid        NOT NULL,
  amount         numeric     NOT NULL,
  score          int         NOT NULL,
  evidence       jsonb       NOT NULL,
  hold_status    text        NOT NULL DEFAULT 'held' CHECK (hold_status IN ('held', 'released', 'voided')),
  void_votes     uuid[]      NOT NULL DEFAULT '{}',
  decided_by     uuid,
  decided_note   text,
  auto_released  boolean     NOT NULL DEFAULT false,
  transaction_id uuid,
  created_at     timestamptz NOT NULL DEFAULT now(),
  decided_at     timestamptz,
  UNIQUE (pools_id, users_id)
);
CREATE INDEX IF NOT EXISTS prize_hold_open_idx ON public.prize_hold_table (created_at) WHERE hold_status = 'held';
ALTER TABLE public.prize_hold_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.prize_hold_table FROM PUBLIC, anon, authenticated;

-- An integrity score for a member of a pool (APM measure 5), from what each answer recorded: left the
-- app or tab (-15), copy or paste (-20), a right answer faster than reading allows (-10), focus lost
-- (-5), per question. Evidence only; the decision is people's.
CREATE OR REPLACE FUNCTION public._integrity_score(p_pool uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  WITH sig AS (
    SELECT t.question_tracker_signals AS s, t.question_tracker_question_status AS st, t.question_tracker_time_taken AS tt
    FROM question_tracker_table t
    JOIN pools_question_table pqt ON pqt.pools_question_id = t.pools_question_id
    WHERE pqt.pools_id = p_pool AND t.users_id = p_user
  ), per_q AS (
    SELECT
      (CASE WHEN jsonb_typeof(s->'left_app') = 'number' THEN (s->>'left_app')::numeric ELSE 0 END) > 0 AS left_app,
      ((CASE WHEN jsonb_typeof(s->'copy') = 'number' THEN (s->>'copy')::numeric ELSE 0 END)
        + (CASE WHEN jsonb_typeof(s->'paste') = 'number' THEN (s->>'paste')::numeric ELSE 0 END)) > 0 AS copy_paste,
      (CASE WHEN jsonb_typeof(s->'blur') = 'number' THEN (s->>'blur')::numeric ELSE 0 END) > 0 AS blur,
      (st = 'Question.completed' AND tt < 0.8) AS fast
    FROM sig
  ), pen AS (
    SELECT left_app, copy_paste, blur, fast,
           (CASE WHEN left_app THEN 15 ELSE 0 END) + (CASE WHEN copy_paste THEN 20 ELSE 0 END)
         + (CASE WHEN fast THEN 10 ELSE 0 END) + (CASE WHEN blur THEN 5 ELSE 0 END) AS p
    FROM per_q
  )
  SELECT jsonb_build_object(
    'score', GREATEST(0, 100 - COALESCE(SUM(p), 0))::int,
    'questions', COUNT(*),
    'questions_flagged', COUNT(*) FILTER (WHERE p > 0),
    'left_app', COUNT(*) FILTER (WHERE left_app),
    'copy_paste', COUNT(*) FILTER (WHERE copy_paste),
    'fast', COUNT(*) FILTER (WHERE fast),
    'blur', COUNT(*) FILTER (WHERE blur))
  FROM pen
$function$;
REVOKE ALL ON FUNCTION public._integrity_score(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- Who decides held prizes (owner, 22 Dec 2026): the administrator role only.
CREATE OR REPLACE FUNCTION public._is_examiner(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT p_user IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.users_table ut JOIN public.roles_table rt ON rt.roles_id = ut.roles_id
    WHERE ut.users_id = p_user AND rt.roles_checker = 'Roles.administrator')
$function$;
REVOKE ALL ON FUNCTION public._is_examiner(uuid) FROM PUBLIC, anon, authenticated;

-- Pays a held prize (release), as complete_pool_quiz pays one: the participation payment, the member's
-- paid amount, the pool's totals. True when paid.
CREATE OR REPLACE FUNCTION public._integrity_pay(p_hold uuid, p_by uuid, p_auto boolean, p_note text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE h prize_hold_table; rp jsonb; sp jsonb; tx jsonb; tid uuid;
BEGIN
  SELECT * INTO h FROM prize_hold_table WHERE prize_hold_id = p_hold FOR UPDATE;
  IF NOT FOUND OR h.hold_status <> 'held' THEN RETURN false; END IF;
  SELECT * INTO rp FROM create_or_get_academix_profile(h.users_id);
  SELECT * INTO sp FROM create_or_get_wallet_profile(h.users_id, '', '', '', '');
  IF rp IS NULL OR sp IS NULL THEN RETURN false; END IF;
  SELECT * INTO tx FROM handle_user_payment(h.users_id, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid,
                                            h.amount, 'TransactionType.participation', 'en', '', '', '', '');
  IF tx->>'status' <> 'Payment.success' OR tx->'transaction_details'->>'transaction_id' IS NULL THEN RETURN false; END IF;
  tid := (tx->'transaction_details'->>'transaction_id')::uuid;
  UPDATE transaction_table SET pools_id = h.pools_id WHERE transaction_id = tid;
  UPDATE pools_members_table SET pools_members_paid_amount = h.amount WHERE pools_id = h.pools_id AND users_id = h.users_id;
  UPDATE pools_table
  SET pools_members_paid = COALESCE(pools_members_paid, 0) + h.amount,
      pools_platform_kept = CASE WHEN pools_platform_kept IS NULL THEN NULL ELSE pools_platform_kept - h.amount END
  WHERE pools_id = h.pools_id;
  UPDATE prize_hold_table
  SET hold_status = 'released', decided_by = p_by, decided_note = p_note, auto_released = p_auto, decided_at = now(), transaction_id = tid
  WHERE prize_hold_id = p_hold;
  RETURN true;
END;
$function$;
REVOKE ALL ON FUNCTION public._integrity_pay(uuid, uuid, boolean, text) FROM PUBLIC, anon, authenticated;

-- An administrator decides a held prize (APM measure 6): release (one person) or void (two different
-- people; the prize is not paid, recorded as a failed check). Never their own prize.
CREATE OR REPLACE FUNCTION public.integrity_decide(p_locale text, p_hold_id uuid, p_decision text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); h prize_hold_table;
BEGIN
  IF NOT public._is_examiner(v_user) THEN
    RETURN jsonb_build_object('status', 'Hold.not_allowed');
  END IF;
  SELECT * INTO h FROM prize_hold_table WHERE prize_hold_id = p_hold_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Hold.not_found'); END IF;
  IF h.users_id = v_user THEN RETURN jsonb_build_object('status', 'Hold.not_allowed'); END IF;
  IF h.hold_status <> 'held' THEN RETURN jsonb_build_object('status', 'Hold.decided', 'hold_status', h.hold_status); END IF;
  IF p_decision = 'release' THEN
    IF public._integrity_pay(p_hold_id, v_user, false, p_note) THEN
      RETURN jsonb_build_object('status', 'Hold.released');
    END IF;
    RETURN jsonb_build_object('status', 'Hold.payment_failed');
  ELSIF p_decision = 'void' THEN
    IF v_user = ANY (h.void_votes) THEN RETURN jsonb_build_object('status', 'Hold.already_voted'); END IF;
    UPDATE prize_hold_table SET void_votes = void_votes || v_user, decided_note = COALESCE(p_note, decided_note)
    WHERE prize_hold_id = p_hold_id RETURNING * INTO h;
    IF cardinality(h.void_votes) >= 2 THEN
      UPDATE prize_hold_table SET hold_status = 'voided', decided_by = v_user, decided_at = now() WHERE prize_hold_id = p_hold_id;
      UPDATE pools_members_table SET pools_members_paid_amount = -(h.amount) WHERE pools_id = h.pools_id AND users_id = h.users_id;
      RETURN jsonb_build_object('status', 'Hold.voided');
    END IF;
    RETURN jsonb_build_object('status', 'Hold.void_pending', 'votes', cardinality(h.void_votes));
  END IF;
  RETURN jsonb_build_object('status', 'Hold.bad_decision');
END;
$function$;

-- The review queue for administrators: open holds, oldest first, with the evidence.
CREATE OR REPLACE FUNCTION public.integrity_holds(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN
    RETURN jsonb_build_object('status', 'Hold.not_allowed');
  END IF;
  RETURN jsonb_build_object('status', 'Hold.list', 'holds', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'prize_hold_id', h.prize_hold_id, 'pools_id', h.pools_id, 'amount', h.amount, 'score', h.score, 'evidence', h.evidence,
      'void_votes', cardinality(h.void_votes), 'you_voted', auth.uid() = ANY (h.void_votes),
      'created_at', h.created_at, 'release_at', h.created_at + INTERVAL '72 hours',
      'topic', (SELECT translation FROM translate(t.topics_identity, p_locale)),
      'player', get_user_fields(h.users_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])
    ) ORDER BY h.created_at)
    FROM prize_hold_table h
    JOIN pools_table p ON p.pools_id = h.pools_id
    LEFT JOIN topics_table t ON t.topics_id = p.topics_id
    WHERE h.hold_status = 'held'), '[]'::jsonb));
END;
$function$;

-- Your own prize in a pool, if it is being checked (the result screens say so).
CREATE OR REPLACE FUNCTION public.integrity_my_hold(p_locale text, p_pool_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT COALESCE((
    SELECT jsonb_build_object('status', 'Hold.' || h.hold_status, 'amount', h.amount, 'release_at', h.created_at + INTERVAL '72 hours')
    FROM prize_hold_table h WHERE h.pools_id = p_pool_id AND h.users_id = auth.uid()
  ), jsonb_build_object('status', 'Hold.none'))
$function$;

-- Nobody decided in 72 hours: the prize is paid (owner, 22 Dec 2026). Run every 15 minutes by pg_cron.
CREATE OR REPLACE FUNCTION public.integrity_release_overdue()
 RETURNS int
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE r record; n int := 0;
BEGIN
  FOR r IN SELECT prize_hold_id FROM prize_hold_table WHERE hold_status = 'held' AND created_at < now() - INTERVAL '72 hours' ORDER BY created_at LOOP
    IF public._integrity_pay(r.prize_hold_id, NULL, true, 'released after 72 hours without a decision') THEN n := n + 1; END IF;
  END LOOP;
  RETURN n;
END;
$function$;
REVOKE ALL ON FUNCTION public.integrity_release_overdue() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.integrity_decide(text, uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.integrity_holds(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.integrity_my_hold(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.integrity_decide(text, uuid, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.integrity_holds(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.integrity_my_hold(text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.complete_pool_quiz(p_pool_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  v_integrity       JSONB;  -- _quiz_04
  results             JSONB[];
  result              JSONB;
  member              UUID;
  member_rank         INT;
  member_category     TEXT;
  members_size        INT;
  r_id                UUID;
  t_id                UUID;
  price_amount        NUMERIC;
  paid_amount         NUMERIC;
  status              TEXT;
  verify              JSONB;
  transaction_check   BOOLEAN;
  redeemable_check    BOOLEAN;
  sender_profile      JSONB;
  receiver_profile    JSONB;
  transaction_details JSONB;
  pool_data           RECORD;
  unpaid_count        INT;
  members_paid_total  NUMERIC;
  i                   INT;
BEGIN

  -- ── [1] Lock pool row ─────────────────────────────────────────────────────
  SELECT * INTO pool_data
  FROM pools_table
  WHERE pools_id = p_pool_id
  FOR UPDATE;

  IF NOT FOUND THEN RETURN; END IF;

  -- ── [2] Guard: must be rewarded and not yet completed ─────────────────────
  IF pool_data.pools_rewarded_at IS NULL OR pool_data.pools_completed_at IS NOT NULL THEN
    RETURN;
  END IF;

  -- ── [3] Load all members ordered by rank ──────────────────────────────────
  SELECT
    array_agg(
      jsonb_build_object(
        'users_id',       pmt.users_id,
        'rank',           pmt.pools_members_rank,
        'category',       pmt.pools_members_category,
        'amount',         pmt.pools_members_price,
        'paid',           pmt.pools_members_paid_amount,
        'redeemable_id',  pmt.redeemable_id,
        'transaction_id', pmt.transaction_id
      ) ORDER BY pmt.pools_members_rank
    ),
    COUNT(pmt.pools_members_id)
  INTO results, members_size
  FROM pools_members_table pmt
  WHERE pmt.pools_id = pool_data.pools_id;

  IF results IS NULL OR array_length(results, 1) = 0 THEN
    RETURN;
  END IF;

  -- ── [4] Process each member ───────────────────────────────────────────────
  FOR i IN 1..array_length(results, 1) LOOP
    result          := results[i];
    member          := (result->>'users_id')::UUID;
    member_rank     := (result->>'rank')::INT;
    member_category := (result->>'category')::TEXT;
    -- _results_01: no prize is a prize of 0, not a NULL that leaves the member unpaid forever.
    price_amount    := COALESCE((result->>'amount')::NUMERIC, 0);
    paid_amount     := (result->>'paid')::NUMERIC;
    r_id            := (result->>'redeemable_id')::UUID;
    t_id            := (result->>'transaction_id')::UUID;

    -- Reset per-iteration state
    transaction_check   := FALSE;
    redeemable_check    := FALSE;
    transaction_details := NULL;

    -- Skip members already processed (NULL = not yet processed)
    IF paid_amount IS NOT NULL THEN
      CONTINUE;
    END IF;

    -- ── [4a] Verify transaction status ────────────────────────────────────────
    -- t_id present → must be a successful transaction
    -- t_id absent  → redeemable_id presence is sufficient
    IF t_id IS NOT NULL THEN
      SELECT tt.transaction_receiver_status INTO status
      FROM transaction_table tt
      WHERE tt.transaction_id = t_id;

      transaction_check := (status = 'TransactionStatus.success');
    ELSE
      transaction_check := (r_id IS NOT NULL);
    END IF;

    -- ── [4b] Verify redeemable / rule ─────────────────────────────────────────
    -- r_id present → validate against pool rule
    -- r_id absent  → transaction_id presence is sufficient
    IF r_id IS NOT NULL THEN
      SELECT * INTO verify FROM verify_code_rule(
        member,
        r_id,
        jsonb_build_object(
          'category', member_category,
          'rank',     member_rank
        )
      );
      redeemable_check := (verify->'check_data'->>'overall_check')::BOOLEAN = TRUE;
    ELSE
      redeemable_check := (t_id IS NOT NULL);
    END IF;

    -- ── [4c] Determine payout amount ──────────────────────────────────────────
    -- Both checks must pass for a positive payout.
    -- Negative = failure marker — permanent, auditable, admin can reset.
    IF transaction_check = TRUE AND redeemable_check = TRUE THEN
      paid_amount := price_amount;
    ELSE
      paid_amount := -(price_amount);
    END IF;

    -- _quiz_04 (APM measures 5-6; owner, 22 Dec 2026): a prize waits for review when the answers'
    -- signals and timing say so (score under 60, from 2+ questions: never one slip alone). A held
    -- prize stays unpaid (NULL) and does not stop the pool completing; an administrator releases or
    -- voids it, or it is released after 72 hours. Scored once: a decided hold is never re-scored.
    IF paid_amount > 0 THEN
      IF EXISTS (SELECT 1 FROM prize_hold_table ph WHERE ph.pools_id = p_pool_id AND ph.users_id = member AND ph.hold_status = 'held') THEN
        CONTINUE;
      END IF;
      IF NOT EXISTS (SELECT 1 FROM prize_hold_table ph WHERE ph.pools_id = p_pool_id AND ph.users_id = member) THEN
        v_integrity := public._integrity_score(p_pool_id, member);
        IF (v_integrity->>'score')::int < 60 AND (v_integrity->>'questions_flagged')::int >= 2 THEN
          INSERT INTO prize_hold_table (pools_id, users_id, amount, score, evidence)
          VALUES (p_pool_id, member, paid_amount, (v_integrity->>'score')::int, v_integrity)
          ON CONFLICT (pools_id, users_id) DO NOTHING;
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- ── [4d] Resolve payment profiles ─────────────────────────────────────────
    SELECT * INTO receiver_profile FROM create_or_get_academix_profile(member);
    SELECT * INTO sender_profile   FROM create_or_get_wallet_profile(member,'','','','');

    IF sender_profile IS NULL OR receiver_profile IS NULL THEN
      -- Cannot pay without profiles — leave paid_amount NULL for retry
      CONTINUE;
    END IF;

    -- ── [4e] Execute payment for positive amounts ──────────────────────────────
    IF paid_amount > 0 THEN
      SELECT * INTO transaction_details FROM handle_user_payment(
        member,
        (sender_profile->>'payment_profile_id')::UUID,
        (receiver_profile->>'payment_profile_id')::UUID,
        paid_amount,
        'TransactionType.participation',
        'en',
        '', '', '', ''
      );
    END IF;

    -- ── [4f] Record result ─────────────────────────────────────────────────────
    --
    -- paid_amount < 0 → verification failed — record failure marker immediately.
    --                   Skipped on all future retries. Admin can reset to NULL.
    --
    -- paid_amount > 0 → record only on confirmed Payment.success.
    --                   If handle_user_payment fails unexpectedly,
    --                   paid_amount stays NULL and member is retried next run.
    -- _results_01: a 0-coin prize is recorded as 0. It matched neither branch, so the member stayed
    -- unpaid and the pool never completed (missing from history, the last 24 hours and progress).
    IF paid_amount <= 0 THEN

      UPDATE pools_members_table
      SET pools_members_paid_amount = paid_amount
      WHERE pools_id = pool_data.pools_id AND users_id = member;

    ELSIF paid_amount > 0
      AND (transaction_details->'transaction_details'->>'transaction_id')::UUID IS NOT NULL
      AND (transaction_details->>'status')::TEXT = 'Payment.success'
    THEN

      -- Link participation transaction back to this pool
      UPDATE transaction_table
      SET pools_id = p_pool_id
      WHERE transaction_id =
        (transaction_details->'transaction_details'->>'transaction_id')::UUID;

      UPDATE pools_members_table
      SET pools_members_paid_amount = paid_amount
      WHERE pools_id = pool_data.pools_id AND users_id = member;

    END IF;

  END LOOP;

  -- ── [5] Mark pool complete only when all members are processed ────────────
  --
  --    Any member with paid_amount IS NULL means retry is still needed.
  --    Negative amounts are processed — they do not block completion.
  SELECT COUNT(*) INTO unpaid_count
  FROM pools_members_table
  WHERE pools_id = p_pool_id
    AND pools_members_paid_amount IS NULL
    -- _quiz_04: a prize held for review does not stop the pool completing.
    AND NOT EXISTS (SELECT 1 FROM prize_hold_table ph
                    WHERE ph.pools_id = p_pool_id AND ph.users_id = pools_members_table.users_id AND ph.hold_status = 'held');

  IF unpaid_count = 0 THEN

    -- Sum only positive paid amounts — negative = failed verification,
    -- not a real payment, excluded from the financial summary.
    SELECT COALESCE(SUM(pools_members_paid_amount), 0) INTO members_paid_total
    FROM pools_members_table
    WHERE pools_id = p_pool_id
      AND pools_members_paid_amount > 0;

    UPDATE pools_table
    SET
      pools_completed_at = clock_timestamp(),
      -- Record total actually paid to players (positive amounts only)
      pools_members_paid = members_paid_total
    WHERE pools_id = pool_data.pools_id;

  END IF;

END;
$function$;

DO $test$
DECLARE v_a uuid; v_b uuid; v_c uuid; v_d uuid; v_topic uuid; v_ch uuid; v_pool uuid; v_tx uuid[]; v_admin uuid;
        v_q1 uuid; v_q2 uuid; v_pq1 uuid; v_pq2 uuid; h1 uuid; h2 uuid; r jsonb; v_paid numeric; v_done text; v_score jsonb;
BEGIN
  -- Four people who have played (they have wallets); a successful transaction to stand for the entry.
  SELECT u INTO v_a FROM (SELECT DISTINCT users_id AS u FROM pools_members_table ORDER BY 1 LIMIT 1 OFFSET 0) s;
  SELECT u INTO v_b FROM (SELECT DISTINCT users_id AS u FROM pools_members_table ORDER BY 1 LIMIT 1 OFFSET 1) s;
  SELECT u INTO v_c FROM (SELECT users_id AS u FROM users_table WHERE users_id NOT IN (v_a, v_b) ORDER BY 1 LIMIT 1 OFFSET 0) s;
  SELECT u INTO v_d FROM (SELECT users_id AS u FROM users_table WHERE users_id NOT IN (v_a, v_b) ORDER BY 1 LIMIT 1 OFFSET 1) s;
  SELECT array_agg(transaction_id) INTO v_tx FROM (SELECT transaction_id FROM transaction_table WHERE transaction_receiver_status = 'TransactionStatus.success'
    AND transaction_id NOT IN (SELECT transaction_id FROM pools_members_table WHERE transaction_id IS NOT NULL) LIMIT 3) s;
  IF cardinality(v_tx) < 3 THEN RAISE EXCEPTION 'TEST: not enough free transactions'; END IF;
  SELECT roles_id INTO v_admin FROM roles_table WHERE roles_checker = 'Roles.administrator' LIMIT 1;
  IF v_admin IS NULL THEN RAISE EXCEPTION 'TEST: no administrator role'; END IF;
  SELECT challenge_id INTO v_ch FROM challenge_table WHERE challenge_max_participants >= 3 ORDER BY challenge_max_participants DESC LIMIT 1;
  SELECT qt.topics_id INTO v_topic FROM questions_table qt GROUP BY qt.topics_id HAVING count(*) >= 2 LIMIT 1;
  SELECT questions_id INTO v_q1 FROM questions_table WHERE topics_id = v_topic ORDER BY 1 LIMIT 1;
  SELECT questions_id INTO v_q2 FROM questions_table WHERE topics_id = v_topic ORDER BY 1 LIMIT 1 OFFSET 1;

  INSERT INTO pools_table (topics_id, challenge_id, pools_locale) VALUES (v_topic, v_ch, 'en') RETURNING pools_id INTO v_pool;
  INSERT INTO pools_question_table (pools_id, questions_id, users_id) VALUES (v_pool, v_q1, v_a) RETURNING pools_question_id INTO v_pq1;
  INSERT INTO pools_question_table (pools_id, questions_id, users_id) VALUES (v_pool, v_q2, v_a) RETURNING pools_question_id INTO v_pq2;
  INSERT INTO pools_members_table (pools_id, users_id, transaction_id, pools_members_price, pools_members_rank, pools_members_category)
  VALUES (v_pool, v_a, v_tx[1], 500, 1, 'Position.top'), (v_pool, v_b, v_tx[2], 200, 2, 'Position.mid');
  -- A: left the app and pasted on both questions. B: one slip on one question only (never held).
  INSERT INTO question_tracker_table (pools_question_id, users_id, question_tracker_time_taken, question_tracker_question_status, question_tracker_signals) VALUES
    (v_pq1, v_a, 6, 'Question.completed', '{"left_app": 1, "paste": 1}'), (v_pq2, v_a, 0.4, 'Question.completed', '{"left_app": 2, "copy": 1}'),
    (v_pq1, v_b, 5, 'Question.completed', '{"left_app": 1, "copy": 1, "paste": 2}'), (v_pq2, v_b, 7, 'Question.completed', '{}');
  UPDATE pools_table SET pools_status = 'Pools.closed', pools_rewarded_at = now()::text WHERE pools_id = v_pool;

  v_score := _integrity_score(v_pool, v_a);
  PERFORM complete_pool_quiz(v_pool);
  SELECT pools_completed_at INTO v_done FROM pools_table WHERE pools_id = v_pool;
  IF v_done IS NULL THEN RAISE EXCEPTION 'TEST: a held prize stopped the pool completing'; END IF;
  SELECT pools_members_paid_amount INTO v_paid FROM pools_members_table WHERE pools_id = v_pool AND users_id = v_a;
  IF v_paid IS NOT NULL THEN RAISE EXCEPTION 'TEST: A was paid despite the signals (%)', v_paid; END IF;
  SELECT pools_members_paid_amount INTO v_paid FROM pools_members_table WHERE pools_id = v_pool AND users_id = v_b;
  IF v_paid IS DISTINCT FROM 200 THEN RAISE EXCEPTION 'TEST: B (one slip) was not paid (%)', v_paid; END IF;
  SELECT prize_hold_id INTO h1 FROM prize_hold_table WHERE pools_id = v_pool AND users_id = v_a AND hold_status = 'held';
  IF h1 IS NULL THEN RAISE EXCEPTION 'TEST: no hold for A'; END IF;

  -- What A sees.
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  IF integrity_my_hold('en', v_pool)->>'status' <> 'Hold.held' THEN RAISE EXCEPTION 'TEST: A is not told'; END IF;
  IF integrity_holds('en')->>'status' <> 'Hold.not_allowed' THEN RAISE EXCEPTION 'TEST: a player saw the queue'; END IF;

  -- Two administrators void it; one vote is not enough.
  UPDATE users_table SET roles_id = v_admin WHERE users_id IN (v_c, v_d);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_c, 'role', 'authenticated')::text, true);
  IF jsonb_array_length(integrity_holds('en')->'holds') < 1 THEN RAISE EXCEPTION 'TEST: queue empty'; END IF;
  r := integrity_decide('en', h1, 'void', 'pasted answers');
  IF r->>'status' <> 'Hold.void_pending' THEN RAISE EXCEPTION 'TEST: one vote %', r; END IF;
  IF integrity_decide('en', h1, 'void')->>'status' <> 'Hold.already_voted' THEN RAISE EXCEPTION 'TEST: voted twice'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_d, 'role', 'authenticated')::text, true);
  r := integrity_decide('en', h1, 'void');
  IF r->>'status' <> 'Hold.voided' THEN RAISE EXCEPTION 'TEST: two votes %', r; END IF;
  SELECT pools_members_paid_amount INTO v_paid FROM pools_members_table WHERE pools_id = v_pool AND users_id = v_a;
  IF v_paid IS DISTINCT FROM -500 THEN RAISE EXCEPTION 'TEST: voided prize recorded as %', v_paid; END IF;

  -- Auto-release after 72 hours: a second hold, aged.
  INSERT INTO prize_hold_table (pools_id, users_id, amount, score, evidence, created_at)
  VALUES (v_pool, v_c, 50, 40, '{}'::jsonb, now() - INTERVAL '73 hours') RETURNING prize_hold_id INTO h2;
  INSERT INTO pools_members_table (pools_id, users_id, transaction_id, pools_members_price, pools_members_rank, pools_members_category)
  VALUES (v_pool, v_c, v_tx[3], 50, 3, 'Position.bot');
  IF integrity_release_overdue() < 1 THEN RAISE EXCEPTION 'TEST: nothing auto-released'; END IF;
  SELECT pools_members_paid_amount INTO v_paid FROM pools_members_table WHERE pools_id = v_pool AND users_id = v_c;
  IF v_paid IS DISTINCT FROM 50 THEN RAISE EXCEPTION 'TEST: auto-release did not pay (%)', v_paid; END IF;

  RAISE EXCEPTION 'DRYRUN_OK score_a=% flagged=% b_paid=200 voided=-500 auto_released=50', v_score->>'score', v_score->>'questions_flagged';
END
$test$;
ROLLBACK;
