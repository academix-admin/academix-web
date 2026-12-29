-- schema:   public
-- function: answer_report_decide(p_locale text, p_questions_id uuid, p_decision text, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.answer_report_decide(p_locale text, p_questions_id uuid, p_decision text, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_02 (owner, 23 Dec 2026). Administrators only, never on a question they wrote or reviewed, or
-- one used in a paid game they played. Dismiss: reports closed, a pause by reports lifted. Uphold: the
-- question is pulled (paid games and practice, for good); every player who reported it before now
-- gets a 100-coin play credit for 7 days; every settled paid game that used it is re-ranked without
-- it and anyone whose prize would have been higher is paid the difference by Academix (the same path
-- as a released prize); nobody gives anything back. Done once per question.
DECLARE
  v_user uuid := auth.uid(); v_q questions_table; v_cid uuid; v_creator uuid; v_reviewer uuid;
  rec record; rp jsonb; sp jsonb; tx jsonb; tid uuid; v_code jsonb;
  v_games int := 0; v_paid int := 0; v_total numeric := 0; v_credits int := 0;
BEGIN
  IF NOT public._may('questions') THEN
    RETURN jsonb_build_object('status', 'Report.not_allowed');
  END IF;
  IF p_decision NOT IN ('uphold', 'dismiss') THEN
    RETURN jsonb_build_object('status', 'Report.bad_decision');
  END IF;
  SELECT * INTO v_q FROM questions_table WHERE questions_id = p_questions_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Report.not_found'); END IF;
  IF v_q.questions_pulled_at IS NOT NULL THEN RETURN jsonb_build_object('status', 'Report.decided'); END IF;
  IF EXISTS (SELECT 1 FROM jsonb_each_text(v_q.questions_created_by) c WHERE c.value = v_user::text)
     OR EXISTS (SELECT 1 FROM jsonb_each_text(v_q.questions_reviewed_by) c WHERE c.value = v_user::text)
     OR EXISTS (SELECT 1 FROM _correction_pools(p_questions_id) p(pools_id)
                JOIN pools_members_table m ON m.pools_id = p.pools_id AND m.users_id = v_user) THEN
    RETURN jsonb_build_object('status', 'Report.conflict');
  END IF;

  IF p_decision = 'dismiss' THEN
    UPDATE answer_report_table SET report_status = 'dismissed', decided_at = now(), decided_by = v_user
    WHERE questions_id = p_questions_id AND report_status = 'open';
    UPDATE questions_table SET questions_suspended_at = NULL WHERE questions_id = p_questions_id;
    RETURN jsonb_build_object('status', 'Report.dismissed');
  END IF;

  -- [_staff_01] re-ranking a settled paid game pays people: an administrator decides that one.
  IF NOT public._is_examiner(v_user) AND EXISTS (SELECT 1 FROM _correction_pools(p_questions_id)) THEN RETURN jsonb_build_object('status', 'Report.needs_admin'); END IF;
  -- Uphold.
  v_creator := NULLIF((SELECT value FROM jsonb_each_text(v_q.questions_created_by) LIMIT 1), '')::uuid;
  v_reviewer := NULLIF((SELECT value FROM jsonb_each_text(v_q.questions_reviewed_by) LIMIT 1), '')::uuid;
  UPDATE questions_table SET questions_pulled_at = now(), questions_suspended_at = COALESCE(questions_suspended_at, now())
  WHERE questions_id = p_questions_id;
  INSERT INTO question_correction_table (questions_id, decided_by, note, creator_id, reviewer_id)
  VALUES (p_questions_id, v_user, NULLIF(btrim(COALESCE(p_note, '')), ''), v_creator, v_reviewer)
  RETURNING correction_id INTO v_cid;

  -- The reporters' play credit.
  FOR rec IN SELECT answer_report_id, users_id FROM answer_report_table
             WHERE questions_id = p_questions_id AND report_status = 'open' FOR UPDATE LOOP
    v_code := public._play_credit(rec.users_id, 100, 'REPORT', now() + interval '7 days', 'REPORT');
    UPDATE answer_report_table SET report_status = 'upheld', decided_at = now(), decided_by = v_user,
           reward_code_id = (v_code->>'redeem_code_id')::uuid
    WHERE answer_report_id = rec.answer_report_id;
    v_credits := v_credits + 1;
  END LOOP;

  -- Settled paid games, re-ranked without the question.
  FOR rec IN
    SELECT p.pools_id, r.users_id, r.old_rank, r.new_rank, r.old_price, r.new_price,
           GREATEST(r.new_price - r.old_price, 0) AS diff,
           EXISTS (SELECT 1 FROM prize_hold_table h WHERE h.pools_id = p.pools_id AND h.users_id = r.users_id AND h.hold_status IN ('held', 'voided')) AS held
    FROM _correction_pools(p_questions_id) p(pools_id), LATERAL _correction_ranks(p.pools_id, p_questions_id) r
  LOOP
    IF rec.diff <= 0 THEN CONTINUE; END IF;
    IF rec.held THEN
      INSERT INTO question_correction_pay_table (correction_id, pools_id, users_id, old_rank, new_rank, old_price, new_price, amount, pay_status)
      VALUES (v_cid, rec.pools_id, rec.users_id, rec.old_rank, rec.new_rank, rec.old_price, rec.new_price, rec.diff, 'skipped_hold');
      CONTINUE;
    END IF;
    tid := NULL;
    SELECT * INTO rp FROM create_or_get_academix_profile(rec.users_id);
    SELECT * INTO sp FROM create_or_get_wallet_profile(rec.users_id, '', '', '', '');
    IF rp IS NOT NULL AND sp IS NOT NULL THEN
      SELECT * INTO tx FROM handle_user_payment(rec.users_id, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid,
                                                rec.diff, 'TransactionType.participation', 'en', '', '', '', '');
      IF tx->>'status' = 'Payment.success' THEN tid := (tx->'transaction_details'->>'transaction_id')::uuid; END IF;
    END IF;
    IF tid IS NULL THEN
      INSERT INTO question_correction_pay_table (correction_id, pools_id, users_id, old_rank, new_rank, old_price, new_price, amount, pay_status)
      VALUES (v_cid, rec.pools_id, rec.users_id, rec.old_rank, rec.new_rank, rec.old_price, rec.new_price, rec.diff, 'failed');
      CONTINUE;
    END IF;
    UPDATE transaction_table SET pools_id = rec.pools_id WHERE transaction_id = tid;
    UPDATE pools_members_table SET pools_members_paid_amount = COALESCE(pools_members_paid_amount, 0) + rec.diff
    WHERE pools_id = rec.pools_id AND users_id = rec.users_id;
    UPDATE pools_table
    SET pools_members_paid = COALESCE(pools_members_paid, 0) + rec.diff,
        pools_platform_kept = CASE WHEN pools_platform_kept IS NULL THEN NULL ELSE pools_platform_kept - rec.diff END
    WHERE pools_id = rec.pools_id;
    INSERT INTO question_correction_pay_table (correction_id, pools_id, users_id, old_rank, new_rank, old_price, new_price, amount, pay_status, transaction_id)
    VALUES (v_cid, rec.pools_id, rec.users_id, rec.old_rank, rec.new_rank, rec.old_price, rec.new_price, rec.diff, 'paid', tid);
    v_paid := v_paid + 1;
    v_total := v_total + rec.diff;
  END LOOP;
  SELECT count(*) INTO v_games FROM _correction_pools(p_questions_id);
  UPDATE question_correction_table SET pools_checked = v_games, members_paid = v_paid, total_paid = v_total, credits_given = v_credits
  WHERE correction_id = v_cid;
  RETURN jsonb_build_object('status', 'Report.upheld', 'games', v_games, 'players_paid', v_paid, 'total', v_total, 'credits', v_credits);
END;
$function$

