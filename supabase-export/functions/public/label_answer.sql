-- schema:   public
-- function: label_answer(p_ticket uuid, p_answer text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.label_answer(p_ticket uuid, p_answer text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); t label_ticket_table; w label_worker_table; v_reward numeric := public._label_cfg('label_reward', 2);
        v_paid numeric := 0; v_code jsonb; v_wrong int; v_total int; v_quality numeric; v_status text := 'Label.saved';
BEGIN
  IF p_answer NOT IN ('right', 'wrong', 'unsure') THEN RETURN jsonb_build_object('status', 'Label.bad_request'); END IF;
  UPDATE label_ticket_table SET answer = p_answer, answered_at = now() WHERE ticket_id = p_ticket AND users_id = v_user AND answer IS NULL RETURNING * INTO t;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Label.not_found'); END IF;
  INSERT INTO label_worker_table (users_id) VALUES (v_user) ON CONFLICT (users_id) DO NOTHING;
  SELECT * INTO w FROM label_worker_table WHERE users_id = v_user FOR UPDATE;
  w.answered := w.answered + 1;
  IF t.gold THEN
    w.gold_seen := w.gold_seen + 1;
    IF p_answer = 'wrong' THEN w.gold_right := w.gold_right + 1; END IF;
  ELSIF p_answer IN ('right', 'wrong') THEN
    w.pending := w.pending + v_reward;
    IF p_answer = 'wrong' THEN
      SELECT count(*) FILTER (WHERE answer = 'wrong'), count(*) FILTER (WHERE answer IN ('right', 'wrong')) INTO v_wrong, v_total
        FROM label_ticket_table WHERE questions_id = t.questions_id AND NOT gold AND answer IS NOT NULL;
      IF v_wrong >= 3 AND v_wrong::numeric / GREATEST(v_total, 1) >= 0.6 THEN
        INSERT INTO answer_report_table (questions_id, users_id, reason, note, locale)
        SELECT t.questions_id, lt.users_id, 'Report.wrong_answer', 'From answer checks: ' || v_wrong || ' of ' || v_total || ' said the marked answer is wrong', 'en'
          FROM label_ticket_table lt WHERE lt.questions_id = t.questions_id AND NOT lt.gold AND lt.answer = 'wrong'
        ON CONFLICT (questions_id, users_id) DO NOTHING;
      END IF;
    END IF;
  END IF;
  v_quality := CASE WHEN w.gold_seen = 0 THEN 0 ELSE w.gold_right::numeric / w.gold_seen END;
  IF w.pending >= public._label_cfg('label_payout_at', 20) THEN
    IF w.gold_seen < public._label_cfg('label_min_gold', 5) THEN v_status := 'Label.saved';
    ELSIF v_quality < public._label_cfg('label_min_accuracy', 0.8) THEN v_status := 'Label.quality_low';
    ELSE
      v_code := public._play_credit(v_user, w.pending, 'LABEL', now() + interval '30 days', 'LABEL');
      IF v_code IS NULL THEN v_status := 'Label.pot_empty';
      ELSE v_paid := w.pending; w.paid_total := w.paid_total + w.pending; w.pending := 0; v_status := 'Label.paid';
      END IF;
    END IF;
  END IF;
  UPDATE label_worker_table SET answered = w.answered, gold_seen = w.gold_seen, gold_right = w.gold_right, pending = w.pending,
         paid_total = w.paid_total, updated_at = now() WHERE users_id = v_user;
  RETURN jsonb_build_object('status', v_status, 'paid', v_paid, 'standing', public._label_standing(v_user));
END $function$;
