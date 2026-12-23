-- _hosts_02_rewards: rewards on group and shared quizzes, cash or play credit (ACADEMIX_PLAN 5.4j, §10.2).
BEGIN;
CREATE TABLE IF NOT EXISTS public.share_reward_table (
  share_quiz_id uuid PRIMARY KEY REFERENCES public.share_quiz_table(share_quiz_id),
  host_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('cash', 'credit')),
  amount_each numeric NOT NULL CHECK (amount_each >= 50),
  winners int NOT NULL CHECK (winners BETWEEN 1 AND 500),
  pass_pct int NOT NULL CHECK (pass_pct BETWEEN 50 AND 100),
  fee numeric NOT NULL DEFAULT 0,
  fund_tx uuid,
  fee_tx uuid,
  refund_tx uuid,
  refunded numeric NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'funded' CHECK (status IN ('funded', 'closed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  closed_at timestamptz
);
CREATE TABLE IF NOT EXISTS public.share_reward_winner_table (
  share_quiz_id uuid NOT NULL REFERENCES public.share_reward_table(share_quiz_id),
  users_id uuid NOT NULL,
  share_attempt_id uuid NOT NULL,
  place int NOT NULL,
  paid_as text,
  status text NOT NULL CHECK (status IN ('paid', 'pending', 'expired', 'failed')),
  tx uuid,
  code uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  paid_at timestamptz,
  PRIMARY KEY (share_quiz_id, users_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS share_reward_winner_attempt_idx ON public.share_reward_winner_table (share_attempt_id);
ALTER TABLE public.share_reward_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.share_reward_winner_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.share_reward_table, public.share_reward_winner_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._share_debit(p_user uuid, p_amount numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: take an amount from a player's balance now (a quiz-type payment, settled at once). Null if it did not go through.
DECLARE rp jsonb; sp jsonb; tx jsonb; tid uuid;
BEGIN
  SELECT * INTO rp FROM create_or_get_academix_profile(p_user);
  SELECT * INTO sp FROM create_or_get_wallet_profile(p_user, '', '', '', '');
  IF rp IS NULL OR sp IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO tx FROM handle_user_payment(p_user, (rp->>'payment_profile_id')::uuid, (sp->>'payment_profile_id')::uuid,
                                            p_amount, 'TransactionType.quiz', 'en', '', '', '', '');
  IF tx->>'status' <> 'Payment.success' THEN RETURN NULL; END IF;
  tid := (tx->'transaction_details'->>'transaction_id')::uuid;
  IF tid IS NULL THEN RETURN NULL; END IF;
  UPDATE transaction_table SET transaction_receiver_status = 'TransactionStatus.success' WHERE transaction_id = tid;
  RETURN tid;
END;
$function$;

CREATE OR REPLACE FUNCTION public._share_credit_cash(p_user uuid, p_amount numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: pay an amount to a player's balance (a participation payment, as a released prize).
DECLARE rp jsonb; sp jsonb; tx jsonb;
BEGIN
  SELECT * INTO rp FROM create_or_get_academix_profile(p_user);
  SELECT * INTO sp FROM create_or_get_wallet_profile(p_user, '', '', '', '');
  IF rp IS NULL OR sp IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO tx FROM handle_user_payment(p_user, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid,
                                            p_amount, 'TransactionType.participation', 'en', '', '', '', '');
  IF tx->>'status' <> 'Payment.success' THEN RETURN NULL; END IF;
  RETURN (tx->'transaction_details'->>'transaction_id')::uuid;
END;
$function$;

CREATE OR REPLACE FUNCTION public._share_is_adult(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _hosts_02 (D8: cash is 18+): true only when the date of birth reads and says 18 or over.
  SELECT COALESCE((SELECT CASE WHEN u.users_dob ~ '^\d{4}-\d{2}-\d{2}'
                               THEN substr(u.users_dob, 1, 10)::date <= (current_date - interval '18 years')::date END
                   FROM users_table u WHERE u.users_id = p_user), false)
$function$;

CREATE OR REPLACE FUNCTION public._share_reward_pay(p_quiz uuid, p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: pay one pending winner (an account): cash to the balance if the host chose cash and the winner
-- is 18 or over, otherwise play credit for 30 days.
DECLARE r share_reward_table; w share_reward_winner_table; tid uuid; v_code jsonb;
BEGIN
  SELECT * INTO r FROM share_reward_table WHERE share_quiz_id = p_quiz;
  SELECT * INTO w FROM share_reward_winner_table WHERE share_quiz_id = p_quiz AND users_id = p_user FOR UPDATE;
  IF NOT FOUND OR w.status <> 'pending' THEN RETURN; END IF;
  IF r.kind = 'cash' AND _share_is_adult(p_user) THEN
    tid := _share_credit_cash(p_user, r.amount_each);
    UPDATE share_reward_winner_table SET status = CASE WHEN tid IS NULL THEN 'failed' ELSE 'paid' END, tx = tid, paid_as = 'cash', paid_at = now()
    WHERE share_quiz_id = p_quiz AND users_id = p_user;
  ELSE
    v_code := _play_credit(p_user, r.amount_each, 'GROUP', now() + interval '30 days', 'GROUP');
    UPDATE share_reward_winner_table SET status = 'paid', code = (v_code->>'redeem_code_id')::uuid, paid_as = 'credit', paid_at = now()
    WHERE share_quiz_id = p_quiz AND users_id = p_user;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_reward_fund(p_quiz_id uuid, p_kind text, p_amount_each numeric, p_winners integer, p_pass_pct integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: the host puts up the reward for their open quiz before anyone plays: amount each x winners,
-- plus 10% from their second reward quiz (the first is free). Taken from their balance now.
DECLARE v_uid uuid := auth.uid(); q share_quiz_table; v_total numeric; v_fee numeric; v_first boolean; v_bal numeric; v_tx uuid; v_fee_tx uuid;
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Reward.sign_up'); END IF;
  SELECT * INTO q FROM share_quiz_table WHERE share_quiz_id = p_quiz_id FOR UPDATE;
  IF NOT FOUND OR q.share_quiz_owner <> v_uid THEN RETURN jsonb_build_object('status', 'Reward.not_yours'); END IF;
  IF q.share_quiz_status <> 'open' OR q.share_quiz_plays > 0 THEN RETURN jsonb_build_object('status', 'Reward.too_late'); END IF;
  IF EXISTS (SELECT 1 FROM share_reward_table WHERE share_quiz_id = p_quiz_id) THEN RETURN jsonb_build_object('status', 'Reward.already'); END IF;
  IF p_kind NOT IN ('cash', 'credit') OR COALESCE(p_amount_each, 0) < 50 OR COALESCE(p_winners, 0) NOT BETWEEN 1 AND 500
     OR COALESCE(p_pass_pct, 0) NOT BETWEEN 50 AND 100 THEN
    RETURN jsonb_build_object('status', 'Reward.invalid');
  END IF;
  v_total := round(p_amount_each) * p_winners;
  v_first := NOT EXISTS (SELECT 1 FROM share_reward_table WHERE host_id = v_uid);
  v_fee := CASE WHEN v_first THEN 0 ELSE round(v_total * 0.10) END;
  SELECT users_balance_amount INTO v_bal FROM personal.users_balance_table WHERE users_id = v_uid;
  IF COALESCE(v_bal, 0) < v_total + v_fee THEN
    RETURN jsonb_build_object('status', 'Reward.short', 'needed', v_total + v_fee, 'balance', COALESCE(v_bal, 0));
  END IF;
  v_tx := _share_debit(v_uid, v_total);
  IF v_tx IS NULL THEN RETURN jsonb_build_object('status', 'Reward.payment_failed'); END IF;
  IF v_fee > 0 THEN
    v_fee_tx := _share_debit(v_uid, v_fee);
    IF v_fee_tx IS NULL THEN RAISE EXCEPTION 'share_reward_fee_failed'; END IF;  -- undoes the fund too
  END IF;
  INSERT INTO share_reward_table (share_quiz_id, host_id, kind, amount_each, winners, pass_pct, fee, fund_tx, fee_tx)
  VALUES (p_quiz_id, v_uid, p_kind, round(p_amount_each), p_winners, p_pass_pct, v_fee, v_tx, v_fee_tx);
  RETURN jsonb_build_object('status', 'Reward.funded', 'total', v_total, 'fee', v_fee, 'first_free', v_first);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_reward_quote(p_amount_each numeric, p_winners integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: what a reward would cost the host now (the fund and the fee), before they publish.
DECLARE v_uid uuid := auth.uid(); v_total numeric := round(COALESCE(p_amount_each, 0)) * COALESCE(p_winners, 0); v_first boolean;
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Reward.sign_up'); END IF;
  v_first := NOT EXISTS (SELECT 1 FROM share_reward_table WHERE host_id = v_uid);
  RETURN jsonb_build_object('status', 'Reward.quote', 'total', v_total, 'fee', CASE WHEN v_first THEN 0 ELSE round(v_total * 0.10) END,
    'first_free', v_first, 'balance', COALESCE((SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = v_uid), 0));
END;
$function$;

CREATE OR REPLACE FUNCTION public._share_reward_on_done()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: a play just finished. If the quiz has a reward with places left and the play reached the pass
-- mark, the player wins the next place (first come); an account is paid now, a guest when they sign up.
DECLARE r share_reward_table; v_total int; v_taken int;
BEGIN
  SELECT * INTO r FROM share_reward_table WHERE share_quiz_id = NEW.share_quiz_id AND status = 'funded' FOR UPDATE;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_total := GREATEST(cardinality(NEW.share_attempt_order), 1);
  IF NEW.share_attempt_correct * 100 < r.pass_pct * v_total THEN RETURN NEW; END IF;
  IF NEW.share_attempt_player = r.host_id THEN RETURN NEW; END IF;
  SELECT count(*) INTO v_taken FROM share_reward_winner_table WHERE share_quiz_id = NEW.share_quiz_id AND status IN ('paid', 'pending', 'failed');
  IF v_taken >= r.winners THEN RETURN NEW; END IF;
  INSERT INTO share_reward_winner_table (share_quiz_id, users_id, share_attempt_id, place, status)
  VALUES (NEW.share_quiz_id, NEW.share_attempt_player, NEW.share_attempt_id, v_taken + 1, 'pending')
  ON CONFLICT DO NOTHING;
  IF FOUND AND NOT NEW.share_attempt_guest THEN PERFORM _share_reward_pay(NEW.share_quiz_id, NEW.share_attempt_player); END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public._share_reward_on_claim()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: a guest's play moved to their new account (share_claim): a reward waiting for them is paid.
BEGIN
  UPDATE share_reward_winner_table SET users_id = NEW.share_attempt_player
  WHERE share_attempt_id = NEW.share_attempt_id AND status = 'pending';
  IF FOUND THEN PERFORM _share_reward_pay(NEW.share_quiz_id, NEW.share_attempt_player); END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public._share_reward_on_close()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: the quiz closed. Guests who won but never signed up lose the place; what nobody won (and what
-- could not be paid) goes back to the host's balance. The fee is not returned (§10.2).
DECLARE r share_reward_table; v_paid int; v_back numeric; tid uuid;
BEGIN
  SELECT * INTO r FROM share_reward_table WHERE share_quiz_id = NEW.share_quiz_id AND status = 'funded' FOR UPDATE;
  IF NOT FOUND THEN RETURN NEW; END IF;
  UPDATE share_reward_winner_table SET status = 'expired' WHERE share_quiz_id = NEW.share_quiz_id AND status = 'pending';
  SELECT count(*) INTO v_paid FROM share_reward_winner_table WHERE share_quiz_id = NEW.share_quiz_id AND status = 'paid';
  v_back := (r.winners - v_paid) * r.amount_each;
  IF v_back > 0 THEN tid := _share_credit_cash(r.host_id, v_back); END IF;
  UPDATE share_reward_table SET status = 'closed', closed_at = now(), refunded = CASE WHEN v_back > 0 AND tid IS NOT NULL THEN v_back ELSE 0 END, refund_tx = tid
  WHERE share_quiz_id = NEW.share_quiz_id;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_reward_status(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: a quiz's reward for its page: what it pays, how many places are left, and whether you won.
DECLARE v_uid uuid := auth.uid(); q share_quiz_table; r share_reward_table; w share_reward_winner_table;
BEGIN
  SELECT * INTO q FROM share_quiz_table WHERE share_quiz_code = lower(btrim(coalesce(p_code, '')));
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Reward.none'); END IF;
  SELECT * INTO r FROM share_reward_table WHERE share_quiz_id = q.share_quiz_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Reward.none'); END IF;
  SELECT * INTO w FROM share_reward_winner_table WHERE share_quiz_id = q.share_quiz_id AND users_id = v_uid;
  RETURN jsonb_build_object('status', 'Reward.ok', 'kind', r.kind, 'amount_each', r.amount_each, 'winners', r.winners, 'pass_pct', r.pass_pct,
    'left', GREATEST(r.winners - (SELECT count(*) FROM share_reward_winner_table x WHERE x.share_quiz_id = q.share_quiz_id AND x.status IN ('paid', 'pending', 'failed')), 0),
    'closed', r.status = 'closed', 'refunded', CASE WHEN q.share_quiz_owner = v_uid THEN r.refunded END,
    'you', CASE WHEN w.users_id IS NULL THEN NULL ELSE jsonb_build_object('place', w.place, 'status', w.status, 'paid_as', w.paid_as) END);
END;
$function$;

DROP TRIGGER IF EXISTS share_reward_on_done ON public.share_attempt_table;
CREATE TRIGGER share_reward_on_done AFTER UPDATE OF share_attempt_done ON public.share_attempt_table
  FOR EACH ROW WHEN (OLD.share_attempt_done IS NULL AND NEW.share_attempt_done IS NOT NULL) EXECUTE FUNCTION public._share_reward_on_done();
DROP TRIGGER IF EXISTS share_reward_on_claim ON public.share_attempt_table;
CREATE TRIGGER share_reward_on_claim AFTER UPDATE OF share_attempt_player ON public.share_attempt_table
  FOR EACH ROW WHEN (OLD.share_attempt_guest AND NOT NEW.share_attempt_guest) EXECUTE FUNCTION public._share_reward_on_claim();
DROP TRIGGER IF EXISTS share_reward_on_close ON public.share_quiz_table;
CREATE TRIGGER share_reward_on_close AFTER UPDATE OF share_quiz_status ON public.share_quiz_table
  FOR EACH ROW WHEN (OLD.share_quiz_status = 'open' AND NEW.share_quiz_status <> 'open') EXECUTE FUNCTION public._share_reward_on_close();
REVOKE ALL ON FUNCTION public._share_debit(uuid, numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._share_credit_cash(uuid, numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._share_is_adult(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._share_reward_pay(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._share_reward_on_done() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._share_reward_on_claim() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._share_reward_on_close() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.share_reward_fund(uuid, text, numeric, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_reward_fund(uuid, text, numeric, integer, integer) TO authenticated;
REVOKE ALL ON FUNCTION public.share_reward_quote(numeric, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_reward_quote(numeric, integer) TO authenticated;
REVOKE ALL ON FUNCTION public.share_reward_status(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_reward_status(text) TO authenticated;
COMMIT;

-- _hosts_02b (23 Dec): visitors see a quiz's reward before they play (no personal data without a session).
GRANT EXECUTE ON FUNCTION public.share_reward_status(text) TO anon;
