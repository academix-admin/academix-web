-- schema:   public
-- function: label_next(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.label_next(p_locale text DEFAULT 'en'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); t label_ticket_table; v_q uuid; v_gold boolean; v_marked uuid; v_st jsonb;
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Label.not_signed_in'); END IF;
  IF NOT public._can_earn(v_user) THEN RETURN jsonb_build_object('status', 'Label.phone_needed'); END IF;
  v_st := public._label_standing(v_user);
  -- an item already handed out comes back first: checks cannot be skipped
  SELECT * INTO t FROM label_ticket_table WHERE users_id = v_user AND answer IS NULL ORDER BY issued_at LIMIT 1;
  IF NOT FOUND THEN
    IF (v_st->>'today')::int >= (v_st->>'cap')::int THEN RETURN jsonb_build_object('status', 'Label.daily_done', 'standing', v_st); END IF;
    SELECT q.questions_id INTO v_q FROM questions_table q
     WHERE q.questions_bank IN ('paid', 'practice') AND q.questions_suspended_at IS NULL AND q.questions_pulled_at IS NULL
       AND (SELECT count(*) FROM options_table o WHERE o.questions_id = q.questions_id) >= 2
       AND (SELECT count(*) FROM options_table o WHERE o.questions_id = q.questions_id AND o.options_is_correct) = 1
       AND NOT EXISTS (SELECT 1 FROM label_ticket_table lt WHERE lt.users_id = v_user AND lt.questions_id = q.questions_id)
     ORDER BY random() LIMIT 1;
    IF v_q IS NULL THEN RETURN jsonb_build_object('status', 'Label.none', 'standing', v_st); END IF;
    v_gold := random() < public._label_cfg('label_gold_share', 0.2);
    SELECT options_id INTO v_marked FROM options_table WHERE questions_id = v_q AND options_is_correct = NOT v_gold ORDER BY random() LIMIT 1;
    INSERT INTO label_ticket_table (users_id, questions_id, marked_option_id, gold) VALUES (v_user, v_q, v_marked, v_gold) RETURNING * INTO t;
  END IF;
  RETURN jsonb_build_object('status', 'Label.ok', 'ticket_id', t.ticket_id,
    'question', (SELECT coalesce(questions_identity->>p_locale, questions_identity->>'default', questions_identity->>'en') FROM questions_table WHERE questions_id = t.questions_id),
    'options', (SELECT jsonb_agg(jsonb_build_object('text', coalesce(o.options_identity->>p_locale, o.options_identity->>'default', o.options_identity->>'en'),
                                                   'marked', o.options_id = t.marked_option_id) ORDER BY o.options_created_at, o.options_id)
                FROM options_table o WHERE o.questions_id = t.questions_id),
    'standing', v_st);
END $function$

