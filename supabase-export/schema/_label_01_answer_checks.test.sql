BEGIN;

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('label_reward', '2', 'Coins per Right/Wrong on a real answer check (_label_01).'),
  ('label_payout_at', '20', 'Pending coins paid as one play credit once reached (_label_01).'),
  ('label_daily_cap', '100', 'Answer checks a player can do in a day (_label_01).'),
  ('label_min_gold', '5', 'Planted checks seen before any pay (_label_01).'),
  ('label_min_accuracy', '0.8', 'Share of planted checks caught needed for pay (_label_01).'),
  ('label_gold_share', '0.2', 'Share of items that are planted checks (_label_01).')
ON CONFLICT (config_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.label_ticket_table (
  ticket_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  questions_id uuid NOT NULL,
  marked_option_id uuid NOT NULL,
  gold boolean NOT NULL,
  answer text CHECK (answer IN ('right', 'wrong', 'unsure')),
  issued_at timestamptz NOT NULL DEFAULT now(),
  answered_at timestamptz,
  UNIQUE (users_id, questions_id)
);
CREATE INDEX IF NOT EXISTS label_ticket_question_idx ON public.label_ticket_table (questions_id) WHERE NOT gold AND answer IS NOT NULL;
CREATE INDEX IF NOT EXISTS label_ticket_user_idx ON public.label_ticket_table (users_id, issued_at DESC);
CREATE TABLE IF NOT EXISTS public.label_worker_table (
  users_id uuid PRIMARY KEY,
  answered int NOT NULL DEFAULT 0,
  gold_seen int NOT NULL DEFAULT 0,
  gold_right int NOT NULL DEFAULT 0,
  pending numeric NOT NULL DEFAULT 0,
  paid_total numeric NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.label_ticket_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.label_worker_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.label_ticket_table, public.label_worker_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._label_cfg(k text, d numeric) RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT coalesce((SELECT config_value FROM platform_config_table WHERE config_key = k)::numeric, d)
$f$;

-- The labeller's standing: today, quality, pending, paid.
CREATE OR REPLACE FUNCTION public._label_standing(p_user uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT jsonb_build_object(
    'today', (SELECT count(*) FROM label_ticket_table WHERE users_id = p_user AND answered_at >= date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos'),
    'cap', public._label_cfg('label_daily_cap', 100),
    'answered', coalesce(w.answered, 0), 'checks_seen', coalesce(w.gold_seen, 0),
    'quality', CASE WHEN coalesce(w.gold_seen, 0) = 0 THEN NULL ELSE round(w.gold_right::numeric / w.gold_seen, 2) END,
    'min_checks', public._label_cfg('label_min_gold', 5), 'min_quality', public._label_cfg('label_min_accuracy', 0.8),
    'pending', coalesce(w.pending, 0), 'paid_total', coalesce(w.paid_total, 0),
    'reward', public._label_cfg('label_reward', 2), 'payout_at', public._label_cfg('label_payout_at', 20))
  FROM (SELECT 1) x LEFT JOIN label_worker_table w ON w.users_id = p_user
$f$;

CREATE OR REPLACE FUNCTION public.label_next(p_locale text DEFAULT 'en') RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;

CREATE OR REPLACE FUNCTION public.label_answer(p_ticket uuid, p_answer text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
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
END $f$;

CREATE OR REPLACE FUNCTION public.label_standing() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT jsonb_build_object('status', 'Label.ok', 'standing', public._label_standing(auth.uid()), 'pot', public._credit_pot_left('labelling'))
$f$;

REVOKE ALL ON FUNCTION public._label_cfg(text, numeric), public._label_standing(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.label_next(text), public.label_answer(uuid, text), public.label_standing() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.label_next(text), public.label_answer(uuid, text), public.label_standing() TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public._credit_pot_of(p_source text, p_description text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT CASE upper(coalesce(p_source, ''))
    WHEN 'STREAK' THEN 'streak' WHEN 'MISSION' THEN 'mission' WHEN 'ACHIEVEMENT' THEN 'achievement'
    WHEN 'LEVEL' THEN 'level' WHEN 'REFERRAL' THEN 'invite' WHEN 'REPORT' THEN 'report'
    WHEN 'ADVERT' THEN 'advert' WHEN 'HUNT' THEN 'hunt' WHEN 'LABEL' THEN 'labelling' ELSE 'promo' END
$function$;
CREATE OR REPLACE FUNCTION public.treasury_fund(p_amount numeric, p_source text, p_note text DEFAULT NULL::text, p_pot text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_cut numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_advert_cut')::numeric, 0.40);
        v_split jsonb := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_pot_split')::jsonb, '{}'::jsonb);
        k text; v text;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Treasury.not_allowed'); END IF;
  IF p_source NOT IN ('advert', 'sponsor', 'owner') OR coalesce(p_amount, 0) <= 0
     OR (p_pot IS NOT NULL AND p_pot NOT IN ('streak', 'mission', 'achievement', 'level', 'invite', 'report', 'promo', 'advert', 'hunt', 'labelling')) THEN
    RETURN jsonb_build_object('status', 'Treasury.bad_request');
  END IF;
  IF p_source = 'advert' THEN
    PERFORM _treasury_post('fund', round(p_amount * (1 - v_cut), 2), 'advert', NULL, NULL, auth.uid(), p_note, 'advert');
    PERFORM _treasury_fill(round(p_amount * v_cut, 2), 'advert cut', NULL, p_note);
  ELSIF p_pot IS NOT NULL THEN
    PERFORM _treasury_post('fund', p_amount, p_source, NULL, NULL, auth.uid(), p_note, p_pot);
  ELSE
    FOR k, v IN SELECT * FROM jsonb_each_text(v_split) LOOP
      PERFORM _treasury_post('fund', round(p_amount * v::numeric, 2), p_source, NULL, NULL, auth.uid(), p_note, k);
    END LOOP;
  END IF;
  RETURN jsonb_build_object('status', 'Treasury.ok', 'pots', (SELECT jsonb_object_agg(pot, balance) FROM credit_pot_table));
END $function$;

DO $t$ DECLARE u uuid; u2 uuid; u3 uuid; r jsonb; i int; tk uuid; v_q uuid; is_gold boolean; v_paid numeric := 0;
BEGIN
  SELECT users_id INTO u FROM users_table ORDER BY users_id LIMIT 1;
  UPDATE users_table SET users_phone = coalesce(nullif(users_phone, ''), '+2348000000021') WHERE users_id = u;
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  PERFORM treasury_fund(1000, 'owner', 'labelling test', 'labelling');
  IF _credit_pot_left('labelling') <> 1000 THEN RAISE EXCEPTION 'TEST labelling pot'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  -- an unanswered item comes back (no skipping)
  r := label_next('en'); tk := (r->>'ticket_id')::uuid;
  IF r->>'status' <> 'Label.ok' OR (label_next('en')->>'ticket_id')::uuid <> tk THEN RAISE EXCEPTION 'TEST skip allowed %', r; END IF;
  IF r::text LIKE '%gold%' OR jsonb_array_length(r->'options') < 2 THEN RAISE EXCEPTION 'TEST item leaks or empty %', r; END IF;
  -- a careful labeller: catches every planted check, says Right to real ones; paid once checks and pending allow
  FOR i IN 1..60 LOOP
    r := label_next('en'); tk := (r->>'ticket_id')::uuid;
    SELECT t.gold INTO is_gold FROM label_ticket_table t WHERE t.ticket_id = tk;
    r := label_answer(tk, CASE WHEN is_gold THEN 'wrong' ELSE 'right' END);
    v_paid := v_paid + coalesce((r->>'paid')::numeric, 0);
  END LOOP;
  IF (r->'standing'->>'checks_seen')::int < 5 THEN RAISE EXCEPTION 'TEST too few checks in 60: %', r->'standing'; END IF;
  IF v_paid <= 0 OR _credit_pot_left('labelling') <> 1000 - v_paid THEN RAISE EXCEPTION 'TEST careful labeller not paid: paid % standing %', v_paid, r->'standing'; END IF;
  -- a lazy labeller (always Right) misses the checks and is not paid
  SELECT users_id INTO u2 FROM users_table WHERE users_id <> u ORDER BY users_id LIMIT 1;
  UPDATE users_table SET users_phone = coalesce(nullif(users_phone, ''), '+2348000000022') WHERE users_id = u2;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  v_paid := 0;
  FOR i IN 1..60 LOOP
    r := label_next('en'); r := label_answer((r->>'ticket_id')::uuid, 'right'); v_paid := v_paid + coalesce((r->>'paid')::numeric, 0);
  END LOOP;
  IF v_paid > 0 OR (r->'standing'->>'quality')::numeric > 0 THEN RAISE EXCEPTION 'TEST lazy labeller paid % %', v_paid, r->'standing'; END IF;
  -- three labellers say a real answer is wrong: each files an answer report
  SELECT lt.questions_id INTO v_q FROM label_ticket_table lt WHERE NOT lt.gold LIMIT 1;
  FOR u3 IN SELECT users_id FROM users_table WHERE users_id NOT IN (u, u2) ORDER BY users_id LIMIT 3 LOOP
    INSERT INTO label_ticket_table (users_id, questions_id, marked_option_id, gold)
    SELECT u3, v_q, options_id, false FROM options_table WHERE questions_id = v_q AND options_is_correct LIMIT 1 RETURNING ticket_id INTO tk;
    UPDATE users_table SET users_phone = coalesce(nullif(users_phone, ''), '+2348000000023') WHERE users_id = u3;
    PERFORM set_config('request.jwt.claims', json_build_object('sub', u3, 'role', 'authenticated')::text, true);
    PERFORM label_answer(tk, 'wrong');
  END LOOP;
  IF (SELECT count(*) FROM answer_report_table WHERE questions_id = v_q AND note LIKE 'From answer checks%') < 3 THEN RAISE EXCEPTION 'TEST consensus did not report'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK no skipping; item hides its kind; careful labeller paid from the labelling pot; lazy labeller unpaid; 3 wrong votes file answer reports';
END $t$;
ROLLBACK;
