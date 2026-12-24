BEGIN;

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('advert_min_bid_view', '10', 'Least an advertiser can bid for a completed rewarded view (_ads_01).'),
  ('advert_min_bid_tap', '20', 'Least an advertiser can bid for a tap (_ads_01).'),
  ('advert_report_pause', '5', 'Reports that pause a live advert for another check (_ads_01).'),
  ('advert_min_fund', '500', 'Least amount moved from the wallet into an advert balance at a time (_ads_01).')
ON CONFLICT (config_key) DO NOTHING;

ALTER TABLE public.advert_campaign_table
  ADD COLUMN IF NOT EXISTS owner_id uuid,
  ADD COLUMN IF NOT EXISTS category text,
  ADD COLUMN IF NOT EXISTS pricing text NOT NULL DEFAULT 'view',
  ADD COLUMN IF NOT EXISTS bid numeric NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS min_age int NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS max_age int,
  ADD COLUMN IF NOT EXISTS countries uuid[],
  ADD COLUMN IF NOT EXISTS languages uuid[],
  ADD COLUMN IF NOT EXISTS review_status text NOT NULL DEFAULT 'approved',
  ADD COLUMN IF NOT EXISTS review_note text,
  ADD COLUMN IF NOT EXISTS reviewed_by uuid,
  ADD COLUMN IF NOT EXISTS reports int NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS owner_spent numeric NOT NULL DEFAULT 0;
DO $c$ BEGIN
  ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_pricing_ok CHECK (pricing IN ('view', 'tap'));
  ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_review_ok CHECK (review_status IN ('waiting', 'approved', 'rejected'));
  ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_category_ok CHECK (category IS NULL OR category IN ('game', 'app', 'website', 'socials', 'product', 'event'));
EXCEPTION WHEN duplicate_object THEN NULL; END $c$;
CREATE INDEX IF NOT EXISTS advert_campaign_owner_idx ON public.advert_campaign_table (owner_id, created_at DESC);
CREATE INDEX IF NOT EXISTS advert_campaign_review_idx ON public.advert_campaign_table (review_status) WHERE review_status = 'waiting';
ALTER TABLE public.advert_view_table ADD COLUMN IF NOT EXISTS charged numeric NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS public.ad_account_table (
  users_id uuid PRIMARY KEY,
  balance numeric NOT NULL DEFAULT 0 CHECK (balance >= 0),
  funded_total numeric NOT NULL DEFAULT 0,
  spent_total numeric NOT NULL DEFAULT 0,
  returned_total numeric NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.ad_account_ledger_table (
  entry_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_at timestamptz NOT NULL DEFAULT now(),
  users_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('fund', 'spend', 'return')),
  amount numeric NOT NULL CHECK (amount > 0),
  campaign_id uuid, transaction_id uuid, note text,
  balance_after numeric NOT NULL
);
CREATE INDEX IF NOT EXISTS ad_account_ledger_user_idx ON public.ad_account_ledger_table (users_id, created_at DESC);
DROP TRIGGER IF EXISTS ad_account_ledger_append_only ON public.ad_account_ledger_table;
CREATE TRIGGER ad_account_ledger_append_only BEFORE UPDATE OR DELETE ON public.ad_account_ledger_table
  FOR EACH ROW EXECUTE FUNCTION public._treasury_ledger_append_only();
CREATE TABLE IF NOT EXISTS public.advert_report_table (
  campaign_id uuid NOT NULL REFERENCES public.advert_campaign_table(campaign_id) ON DELETE CASCADE,
  users_id uuid NOT NULL,
  reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (campaign_id, users_id)
);
ALTER TABLE public.ad_account_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ad_account_ledger_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.advert_report_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.ad_account_table, public.ad_account_ledger_table, public.advert_report_table FROM anon, authenticated;

-- One movement on an advert balance, with its record.
CREATE OR REPLACE FUNCTION public._ad_account_post(p_user uuid, p_kind text, p_amount numeric, p_campaign uuid DEFAULT NULL, p_tx uuid DEFAULT NULL, p_note text DEFAULT NULL)
 RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_bal numeric;
BEGIN
  INSERT INTO ad_account_table (users_id) VALUES (p_user) ON CONFLICT (users_id) DO NOTHING;
  UPDATE ad_account_table
     SET balance = balance + CASE WHEN p_kind = 'fund' THEN p_amount ELSE -p_amount END,
         funded_total = funded_total + CASE WHEN p_kind = 'fund' THEN p_amount ELSE 0 END,
         spent_total = spent_total + CASE WHEN p_kind = 'spend' THEN p_amount ELSE 0 END,
         returned_total = returned_total + CASE WHEN p_kind = 'return' THEN p_amount ELSE 0 END,
         updated_at = now()
   WHERE users_id = p_user RETURNING balance INTO v_bal;
  INSERT INTO ad_account_ledger_table (users_id, kind, amount, campaign_id, transaction_id, note, balance_after)
  VALUES (p_user, p_kind, p_amount, p_campaign, p_tx, p_note, v_bal);
  RETURN v_bal;
END $f$;

-- A player's age from their date of birth (null when unknown or unreadable).
CREATE OR REPLACE FUNCTION public._user_age(p_user uuid) RETURNS int LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v text;
BEGIN
  SELECT users_dob INTO v FROM users_table WHERE users_id = p_user;
  RETURN date_part('year', age(now()::date, v::date))::int;
EXCEPTION WHEN OTHERS THEN RETURN NULL;
END $f$;

-- Academix's share of an advert charge: income map (pots, envelopes) and the platform books.
CREATE OR REPLACE FUNCTION public._advert_income(p_amount numeric, p_campaign uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_adc uuid := public.get_adc_wallet_id();
BEGIN
  IF coalesce(p_amount, 0) <= 0 THEN RETURN; END IF;
  PERFORM public._treasury_fill(p_amount, 'advert cut', NULL, p_campaign::text);
  IF v_adc IS NOT NULL THEN
    INSERT INTO wallet_ledger_table (payment_wallet_id, transaction_id, transaction_type, gross_amount, principal_amount, flutterwave_fee_amount,
                                     our_profit_amount, adc_amount, exchange_rate, currency, method_checker, pools_id, redeem_code_id)
    VALUES (v_adc, NULL, 'profit', p_amount, 0, 0, p_amount, p_amount, 1, 'ADC', 'advert', NULL, NULL);
  END IF;
END $f$;

-- Can this player see this advert: audience, age restriction.
CREATE OR REPLACE FUNCTION public._advert_fits(c public.advert_campaign_table, p_user uuid) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_age int; v_country uuid; v_lang uuid;
BEGIN
  IF c.owner_id = p_user THEN RETURN false; END IF;                     -- nobody is paid for their own advert
  IF c.min_age > 0 OR c.max_age IS NOT NULL THEN
    v_age := public._user_age(p_user);
    IF v_age IS NULL OR v_age < c.min_age OR (c.max_age IS NOT NULL AND v_age > c.max_age) THEN RETURN false; END IF;
  END IF;
  IF c.countries IS NOT NULL OR c.languages IS NOT NULL THEN
    SELECT country_id, language_id INTO v_country, v_lang FROM users_table WHERE users_id = p_user;
    IF c.countries IS NOT NULL AND (v_country IS NULL OR NOT v_country = ANY (c.countries)) THEN RETURN false; END IF;
    IF c.languages IS NOT NULL AND (v_lang IS NULL OR NOT v_lang = ANY (c.languages)) THEN RETURN false; END IF;
  END IF;
  RETURN true;
END $f$;
CREATE OR REPLACE FUNCTION public.advert_next(p_placement text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); c advert_campaign_table; v_view uuid; v_day timestamptz := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos';
        v_paid_today int; v_cap int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_rewarded_daily')::int, 5);
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Advert.not_signed_in'); END IF;
  IF p_placement NOT IN ('rewarded', 'home_banner', 'tonight_sponsor', 'between_rounds') THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  IF p_placement = 'rewarded' THEN
    SELECT count(*) INTO v_paid_today FROM advert_view_table WHERE users_id = v_user AND completed_at >= v_day AND reward > 0;
    IF v_paid_today >= v_cap THEN RETURN jsonb_build_object('status', 'Advert.daily_done', 'cap', v_cap); END IF;
  END IF;
  -- _ads_01: approved adverts the player fits; a player's own advert can afford one more result; best bid x performance first
  SELECT * INTO c FROM advert_campaign_table a
   WHERE a.status = 'live' AND a.review_status = 'approved' AND a.placement = p_placement AND a.starts_at <= now() AND (a.ends_at IS NULL OR a.ends_at > now())
     AND (CASE WHEN a.owner_id IS NULL THEN (p_placement <> 'rewarded' OR a.viewer_budget - a.viewer_spent >= a.reward_per_view)
               ELSE coalesce((SELECT balance FROM ad_account_table WHERE users_id = a.owner_id), 0) >= a.bid END)
     AND (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.users_id = v_user AND v.shown_at >= v_day) < a.per_user_daily
     AND public._advert_fits(a, v_user)
   ORDER BY (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.users_id = v_user AND v.shown_at >= v_day),
            CASE WHEN a.owner_id IS NULL THEN 0 ELSE a.bid * (
              CASE WHEN a.pricing = 'view'
                   THEN ((SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.completed_at IS NOT NULL) + 5.0)
                        / ((SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id) + 10.0)
                   ELSE ((SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.clicked_at IS NOT NULL) + 1.0)
                        / ((SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id) + 20.0) END) END DESC,
            random()
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.none'); END IF;
  INSERT INTO advert_view_table (campaign_id, users_id, placement) VALUES (c.campaign_id, v_user, p_placement) RETURNING view_id INTO v_view;
  RETURN jsonb_build_object('status', 'Advert.ok', 'view_id', v_view, 'advertiser', c.advertiser, 'title', c.title, 'body', c.body,
    'image_url', c.image_url, 'link_url', c.link_url, 'cta', c.cta, 'view_seconds', c.view_seconds,
    'reward', CASE WHEN p_placement <> 'rewarded' THEN 0 WHEN c.owner_id IS NULL THEN c.reward_per_view ELSE round(c.bid * 0.6, 2) END,
    'campaign_id', c.campaign_id, 'category', c.category, 'own', false,
    'paid_today', coalesce(v_paid_today, 0), 'cap', v_cap, 'can_earn', public._can_earn(v_user));
END $function$;
CREATE OR REPLACE FUNCTION public.advert_complete(p_view uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); v advert_view_table; c advert_campaign_table; v_code jsonb; v_day timestamptz := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos';
        v_cap int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_rewarded_daily')::int, 5);
BEGIN
  SELECT * INTO v FROM advert_view_table WHERE view_id = p_view AND users_id = v_user FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  IF v.completed_at IS NOT NULL THEN RETURN jsonb_build_object('status', 'Advert.already'); END IF;
  SELECT * INTO c FROM advert_campaign_table WHERE campaign_id = v.campaign_id FOR UPDATE;
  IF now() < v.shown_at + make_interval(secs => c.view_seconds) THEN RETURN jsonb_build_object('status', 'Advert.too_soon'); END IF;
  IF now() > v.shown_at + interval '1 hour' THEN RETURN jsonb_build_object('status', 'Advert.expired'); END IF;
  IF v.placement <> 'rewarded' OR (c.owner_id IS NULL AND c.reward_per_view <= 0) THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.watched', 'reward', 0);
  END IF;
  IF NOT public._can_earn(v_user) THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.phone_needed');
  END IF;
  IF (SELECT count(*) FROM advert_view_table WHERE users_id = v_user AND completed_at >= v_day AND reward > 0) >= v_cap THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.daily_done', 'cap', v_cap);
  END IF;
  -- _ads_01: a player's own advert: the bid comes from their advert balance; 60% to the viewer, 40% to Academix
  IF c.owner_id IS NOT NULL THEN
    DECLARE v_share numeric := round(c.bid * 0.6, 2); v_owner_bal numeric;
    BEGIN
      SELECT balance INTO v_owner_bal FROM ad_account_table WHERE users_id = c.owner_id FOR UPDATE;
      IF coalesce(v_owner_bal, 0) < c.bid THEN
        UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
        RETURN jsonb_build_object('status', 'Advert.budget_done');
      END IF;
      PERFORM public._ad_account_post(c.owner_id, 'spend', c.bid, c.campaign_id, NULL, 'completed view');
      PERFORM public._treasury_post('fund', v_share, 'advertiser', NULL, NULL, c.owner_id, c.campaign_id::text, 'advert');
      v_code := public._play_credit(v_user, v_share, 'ADVERT', now() + interval '30 days', 'ADVERT');
      IF v_code IS NULL THEN RAISE EXCEPTION 'advert credit not given'; END IF;
      PERFORM public._advert_income(c.bid - v_share, c.campaign_id);
      UPDATE advert_view_table SET completed_at = now(), reward = v_share, charged = c.bid, redeem_code_id = (v_code->>'redeem_code_id')::uuid WHERE view_id = p_view;
      UPDATE advert_campaign_table SET owner_spent = owner_spent + c.bid, updated_at = now() WHERE campaign_id = c.campaign_id;
      RETURN jsonb_build_object('status', 'Advert.paid', 'reward', v_share,
        'paid_today', (SELECT count(*) FROM advert_view_table WHERE users_id = v_user AND completed_at >= v_day AND reward > 0), 'cap', v_cap);
    END;
  END IF;
  IF c.viewer_budget - c.viewer_spent < c.reward_per_view THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.budget_done');
  END IF;
  v_code := public._play_credit(v_user, c.reward_per_view, 'ADVERT', now() + interval '30 days', 'ADVERT');
  IF v_code IS NULL THEN
    UPDATE advert_view_table SET completed_at = now(), reward = 0 WHERE view_id = p_view;
    RETURN jsonb_build_object('status', 'Advert.pot_empty');
  END IF;
  UPDATE advert_view_table SET completed_at = now(), reward = c.reward_per_view, redeem_code_id = (v_code->>'redeem_code_id')::uuid WHERE view_id = p_view;
  UPDATE advert_campaign_table SET viewer_spent = viewer_spent + c.reward_per_view, updated_at = now() WHERE campaign_id = c.campaign_id;
  RETURN jsonb_build_object('status', 'Advert.paid', 'reward', c.reward_per_view,
    'paid_today', (SELECT count(*) FROM advert_view_table WHERE users_id = v_user AND completed_at >= v_day AND reward > 0), 'cap', v_cap);
END $function$;
CREATE OR REPLACE FUNCTION public.advert_click(p_view uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_link text; v_first boolean; ca advert_campaign_table; v_bal numeric;
BEGIN
  SELECT clicked_at IS NULL INTO v_first FROM advert_view_table v WHERE v.view_id = p_view AND v.users_id = auth.uid() FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  UPDATE advert_view_table v SET clicked_at = coalesce(v.clicked_at, now()) WHERE v.view_id = p_view;
  -- _ads_01: the first tap on a player's pay-per-tap advert takes its bid (all to Academix)
  SELECT a.* INTO ca FROM advert_campaign_table a JOIN advert_view_table v ON v.campaign_id = a.campaign_id WHERE v.view_id = p_view;
  IF v_first AND ca.owner_id IS NOT NULL AND ca.pricing = 'tap' THEN
    SELECT balance INTO v_bal FROM ad_account_table WHERE users_id = ca.owner_id FOR UPDATE;
    IF coalesce(v_bal, 0) >= ca.bid THEN
      PERFORM public._ad_account_post(ca.owner_id, 'spend', ca.bid, ca.campaign_id, NULL, 'tap');
      PERFORM public._advert_income(ca.bid, ca.campaign_id);
      UPDATE advert_view_table SET charged = ca.bid WHERE view_id = p_view;
      UPDATE advert_campaign_table SET owner_spent = owner_spent + ca.bid, updated_at = now() WHERE campaign_id = ca.campaign_id;
    END IF;
  END IF;
  SELECT c.link_url INTO v_link FROM advert_campaign_table c JOIN advert_view_table v ON v.campaign_id = c.campaign_id WHERE v.view_id = p_view;
  RETURN jsonb_build_object('status', 'Advert.ok', 'link_url', v_link);
END $function$;
CREATE OR REPLACE FUNCTION public.advert_campaigns_admin()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Advert.ok', 'waiting', (SELECT count(*) FROM advert_campaign_table WHERE review_status = 'waiting'),
    'campaigns', coalesce((SELECT jsonb_agg(to_jsonb(c) || jsonb_build_object(
      'owner', (SELECT users_username FROM users_table u WHERE u.users_id = c.owner_id),
      'owner_balance', (SELECT balance FROM ad_account_table WHERE users_id = c.owner_id),
      'views', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id),
      'taps', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.clicked_at IS NOT NULL),
      'paid_views', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.reward > 0),
      'viewers', (SELECT count(DISTINCT users_id) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id)) ORDER BY c.created_at DESC)
    FROM advert_campaign_table c), '[]'::jsonb));
END $function$;

-- ── Self-serve: the advertiser ──────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.ad_account_fund(p_amount numeric) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'personal' AS $f$
DECLARE v_user uuid := auth.uid(); v_bal numeric; v_tx uuid; v_min numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_min_fund')::numeric, 500);
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Ads.not_signed_in'); END IF;
  IF coalesce(p_amount, 0) < v_min THEN RETURN jsonb_build_object('status', 'Ads.too_small', 'min', v_min); END IF;
  SELECT users_balance_amount INTO v_bal FROM personal.users_balance_table WHERE users_id = v_user;
  IF coalesce(v_bal, 0) < p_amount THEN RETURN jsonb_build_object('status', 'Ads.short', 'balance', coalesce(v_bal, 0)); END IF;
  v_tx := public._share_debit(v_user, round(p_amount, 2));
  IF v_tx IS NULL THEN RETURN jsonb_build_object('status', 'Ads.payment_failed'); END IF;
  UPDATE transaction_table SET transaction_service = 'advert' WHERE transaction_id = v_tx;
  RETURN jsonb_build_object('status', 'Ads.funded', 'balance', public._ad_account_post(v_user, 'fund', round(p_amount, 2), NULL, v_tx, 'from wallet'));
END $f$;

-- The advert balance (all of it, or an amount) back to the wallet, at once.
CREATE OR REPLACE FUNCTION public.ad_account_return(p_amount numeric DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_user uuid := auth.uid(); v_bal numeric; v_amt numeric; rp jsonb; sp jsonb; tx jsonb; v_tx uuid;
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Ads.not_signed_in'); END IF;
  SELECT balance INTO v_bal FROM ad_account_table WHERE users_id = v_user FOR UPDATE;
  v_amt := round(coalesce(p_amount, v_bal, 0), 2);
  IF v_amt <= 0 OR v_amt > coalesce(v_bal, 0) THEN RETURN jsonb_build_object('status', 'Ads.bad_amount', 'balance', coalesce(v_bal, 0)); END IF;
  SELECT * INTO rp FROM create_or_get_academix_profile(v_user);
  SELECT * INTO sp FROM create_or_get_wallet_profile(v_user, '', '', '', '');
  IF rp IS NULL OR sp IS NULL THEN RETURN jsonb_build_object('status', 'Ads.payment_failed'); END IF;
  SELECT * INTO tx FROM handle_user_payment(v_user, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid, v_amt, 'TransactionType.participation', 'en', '', '', '', '');
  IF tx->>'status' <> 'Payment.success' OR tx->'transaction_details'->>'transaction_id' IS NULL THEN RETURN jsonb_build_object('status', 'Ads.payment_failed'); END IF;
  v_tx := (tx->'transaction_details'->>'transaction_id')::uuid;
  UPDATE transaction_table SET transaction_service = 'advert' WHERE transaction_id = v_tx;
  RETURN jsonb_build_object('status', 'Ads.returned', 'amount', v_amt, 'balance', public._ad_account_post(v_user, 'return', v_amt, NULL, v_tx, 'to wallet'));
END $f$;

-- Create or change one's own advert. Any change to what players see goes back for checking.
CREATE OR REPLACE FUNCTION public.advert_my_save(p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_user uuid := auth.uid(); v_id uuid := nullif(p->>'campaign_id', '')::uuid; c advert_campaign_table;
        v_pricing text := coalesce(p->>'pricing', 'view'); v_bid numeric := coalesce((p->>'bid')::numeric, 0);
        v_min numeric; v_place text;
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Ads.not_signed_in'); END IF;
  IF coalesce(trim(p->>'title'), '') = '' OR length(p->>'title') > 80 OR length(coalesce(p->>'body', '')) > 300
     OR coalesce(p->>'category', '') NOT IN ('game', 'app', 'website', 'socials', 'product', 'event') OR v_pricing NOT IN ('view', 'tap')
     OR (coalesce(p->>'link_url', '') <> '' AND p->>'link_url' !~* '^https://') THEN
    RETURN jsonb_build_object('status', 'Ads.bad_request');
  END IF;
  v_min := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = CASE WHEN v_pricing = 'view' THEN 'advert_min_bid_view' ELSE 'advert_min_bid_tap' END)::numeric, 10);
  IF v_bid < v_min THEN RETURN jsonb_build_object('status', 'Ads.bid_too_low', 'min', v_min); END IF;
  v_place := CASE WHEN v_pricing = 'view' THEN 'rewarded' ELSE coalesce(nullif(p->>'placement', ''), 'home_banner') END;
  IF v_place NOT IN ('rewarded', 'home_banner', 'between_rounds') OR (v_pricing = 'tap' AND v_place = 'rewarded') THEN RETURN jsonb_build_object('status', 'Ads.bad_request'); END IF;
  IF v_id IS NULL THEN
    INSERT INTO advert_campaign_table (owner_id, advertiser, title, body, image_url, link_url, cta, category, placement, pricing, bid, min_age, max_age,
                                       countries, languages, view_seconds, reward_per_view, per_user_daily, status, review_status, created_by)
    VALUES (v_user, coalesce(nullif(trim(p->>'advertiser'), ''), (SELECT users_username FROM users_table WHERE users_id = v_user)), trim(p->>'title'), p->>'body',
            p->>'image_url', nullif(p->>'link_url', ''), p->>'cta', p->>'category', v_place, v_pricing, v_bid,
            GREATEST(coalesce((p->>'min_age')::int, 0), 0), (p->>'max_age')::int,
            (SELECT array_agg(x::uuid) FROM jsonb_array_elements_text(p->'countries') x), (SELECT array_agg(x::uuid) FROM jsonb_array_elements_text(p->'languages') x),
            15, 0, 3, 'live', 'waiting', v_user)
    RETURNING campaign_id INTO v_id;
  ELSE
    SELECT * INTO c FROM advert_campaign_table WHERE campaign_id = v_id AND owner_id = v_user FOR UPDATE;
    IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Ads.not_found'); END IF;
    UPDATE advert_campaign_table SET advertiser = coalesce(nullif(trim(p->>'advertiser'), ''), advertiser), title = trim(p->>'title'), body = p->>'body',
           image_url = p->>'image_url', link_url = nullif(p->>'link_url', ''), cta = p->>'cta', category = p->>'category', placement = v_place, pricing = v_pricing,
           bid = v_bid, min_age = GREATEST(coalesce((p->>'min_age')::int, 0), 0), max_age = (p->>'max_age')::int,
           countries = (SELECT array_agg(x::uuid) FROM jsonb_array_elements_text(p->'countries') x),
           languages = (SELECT array_agg(x::uuid) FROM jsonb_array_elements_text(p->'languages') x),
           review_status = CASE WHEN c.title IS DISTINCT FROM trim(p->>'title') OR c.body IS DISTINCT FROM p->>'body' OR c.image_url IS DISTINCT FROM p->>'image_url'
                                     OR c.link_url IS DISTINCT FROM nullif(p->>'link_url', '') OR c.category IS DISTINCT FROM p->>'category'
                                     OR c.min_age IS DISTINCT FROM GREATEST(coalesce((p->>'min_age')::int, 0), 0)
                                THEN 'waiting' ELSE review_status END,
           updated_at = now()
     WHERE campaign_id = v_id;
  END IF;
  RETURN jsonb_build_object('status', 'Ads.saved', 'campaign_id', v_id, 'review_status', (SELECT review_status FROM advert_campaign_table WHERE campaign_id = v_id));
END $f$;

-- Pause, run or end one's own advert (running needs it approved).
CREATE OR REPLACE FUNCTION public.advert_my_status(p_campaign uuid, p_status text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF p_status NOT IN ('live', 'paused', 'ended') THEN RETURN jsonb_build_object('status', 'Ads.bad_request'); END IF;
  UPDATE advert_campaign_table SET status = p_status, updated_at = now() WHERE campaign_id = p_campaign AND owner_id = auth.uid() AND status <> 'ended';
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Ads.not_found'); END IF;
  RETURN jsonb_build_object('status', 'Ads.saved');
END $f$;

-- The advertiser's dashboard: balance, record, every advert with its results.
CREATE OR REPLACE FUNCTION public.ad_dashboard() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'personal' AS $f$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Ads.not_signed_in'); END IF;
  RETURN jsonb_build_object('status', 'Ads.ok',
    'wallet', coalesce((SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = v_user), 0),
    'account', coalesce((SELECT to_jsonb(a) - 'users_id' FROM ad_account_table a WHERE users_id = v_user), jsonb_build_object('balance', 0, 'funded_total', 0, 'spent_total', 0, 'returned_total', 0)),
    'min_fund', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'advert_min_fund'),
    'min_bid_view', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'advert_min_bid_view'),
    'min_bid_tap', (SELECT config_value::numeric FROM platform_config_table WHERE config_key = 'advert_min_bid_tap'),
    'adverts', coalesce((SELECT jsonb_agg(jsonb_build_object('campaign_id', c.campaign_id, 'title', c.title, 'body', c.body, 'advertiser', c.advertiser,
        'image_url', c.image_url, 'link_url', c.link_url, 'cta', c.cta, 'category', c.category, 'placement', c.placement, 'pricing', c.pricing, 'bid', c.bid,
        'min_age', c.min_age, 'max_age', c.max_age, 'countries', c.countries, 'languages', c.languages,
        'status', c.status, 'review_status', c.review_status, 'review_note', c.review_note, 'spent', c.owner_spent, 'created_at', c.created_at,
        'views', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id),
        'completed', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.completed_at IS NOT NULL),
        'taps', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.clicked_at IS NOT NULL),
        'people', (SELECT count(DISTINCT users_id) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id)) ORDER BY c.created_at DESC)
      FROM advert_campaign_table c WHERE c.owner_id = v_user), '[]'::jsonb),
    'record', coalesce((SELECT jsonb_agg(jsonb_build_object('created_at', l.created_at, 'kind', l.kind, 'amount', l.amount, 'note', l.note, 'balance_after', l.balance_after) ORDER BY l.created_at DESC)
      FROM (SELECT * FROM ad_account_ledger_table WHERE users_id = v_user ORDER BY created_at DESC LIMIT 30) l), '[]'::jsonb));
END $f$;

-- ── Players: report an advert ───────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.advert_report(p_view uuid, p_reason text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_campaign uuid; v_n int; v_pause int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_report_pause')::int, 5);
BEGIN
  SELECT campaign_id INTO v_campaign FROM advert_view_table WHERE view_id = p_view AND users_id = auth.uid();
  IF NOT FOUND OR coalesce(trim(p_reason), '') = '' THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  INSERT INTO advert_report_table (campaign_id, users_id, reason) VALUES (v_campaign, auth.uid(), left(trim(p_reason), 300)) ON CONFLICT DO NOTHING;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.reported'); END IF;
  UPDATE advert_campaign_table SET reports = reports + 1 WHERE campaign_id = v_campaign RETURNING reports INTO v_n;
  IF v_n >= v_pause THEN
    UPDATE advert_campaign_table SET review_status = 'waiting', review_note = 'Paused after reports', updated_at = now()
     WHERE campaign_id = v_campaign AND review_status = 'approved';
  END IF;
  RETURN jsonb_build_object('status', 'Advert.reported');
END $f$;

-- ── Administrators: the review queue ────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.advert_review_queue() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Advert.ok', 'adverts', coalesce((SELECT jsonb_agg(jsonb_build_object('campaign_id', c.campaign_id, 'title', c.title, 'body', c.body,
      'advertiser', c.advertiser, 'owner', (SELECT users_username FROM users_table u WHERE u.users_id = c.owner_id), 'image_url', c.image_url, 'link_url', c.link_url,
      'cta', c.cta, 'category', c.category, 'placement', c.placement, 'pricing', c.pricing, 'bid', c.bid, 'min_age', c.min_age, 'max_age', c.max_age,
      'reports', c.reports, 'review_note', c.review_note, 'created_at', c.created_at,
      'reasons', (SELECT coalesce(jsonb_agg(r.reason ORDER BY r.created_at DESC), '[]'::jsonb) FROM advert_report_table r WHERE r.campaign_id = c.campaign_id)) ORDER BY c.updated_at)
    FROM advert_campaign_table c WHERE c.review_status = 'waiting'), '[]'::jsonb));
END $f$;

CREATE OR REPLACE FUNCTION public.advert_review(p_campaign uuid, p_decision text, p_note text DEFAULT NULL) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  IF p_decision NOT IN ('approved', 'rejected') OR (p_decision = 'rejected' AND coalesce(trim(p_note), '') = '') THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  UPDATE advert_campaign_table SET review_status = p_decision, review_note = nullif(trim(coalesce(p_note, '')), ''), reviewed_by = auth.uid(),
         reports = CASE WHEN p_decision = 'approved' THEN 0 ELSE reports END, updated_at = now()
   WHERE campaign_id = p_campaign;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  IF p_decision = 'approved' THEN DELETE FROM advert_report_table WHERE campaign_id = p_campaign; END IF;
  RETURN jsonb_build_object('status', 'Advert.reviewed');
END $f$;

REVOKE ALL ON FUNCTION public._ad_account_post(uuid, text, numeric, uuid, uuid, text), public._user_age(uuid), public._advert_income(numeric, uuid),
  public._advert_fits(public.advert_campaign_table, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.ad_account_fund(numeric), public.ad_account_return(numeric), public.advert_my_save(jsonb), public.advert_my_status(uuid, text),
  public.ad_dashboard(), public.advert_report(uuid, text), public.advert_review_queue(), public.advert_review(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ad_account_fund(numeric), public.ad_account_return(numeric), public.advert_my_save(jsonb), public.advert_my_status(uuid, text),
  public.ad_dashboard(), public.advert_report(uuid, text), public.advert_review_queue(), public.advert_review(uuid, text, text) TO authenticated, service_role;

DO $t$ DECLARE owner uuid; v18 uuid; kid uuid; r jsonb; c uuid; ct uuid; v uuid; w0 numeric; w1 numeric; i int; rep uuid;
BEGIN
  -- an owner with money, an adult viewer and a 13-year-old
  SELECT users_id INTO owner FROM personal.users_balance_table WHERE users_balance_amount >= 2000 ORDER BY users_balance_amount DESC LIMIT 1;
  SELECT users_id INTO v18 FROM users_table WHERE users_id <> owner ORDER BY users_id LIMIT 1;
  SELECT users_id INTO kid FROM users_table WHERE users_id NOT IN (owner, v18) ORDER BY users_id LIMIT 1;
  UPDATE users_table SET users_dob = '2000-01-01', users_phone = coalesce(nullif(users_phone, ''), '+2348000000001') WHERE users_id = v18;
  UPDATE users_table SET users_dob = to_char(now() - interval '13 years', 'YYYY-MM-DD'), users_phone = coalesce(nullif(users_phone, ''), '+2348000000002') WHERE users_id = kid;
  SELECT users_balance_amount INTO w0 FROM personal.users_balance_table WHERE users_id = owner;
  -- the owner moves 1000 from the wallet into an advert balance
  PERFORM set_config('request.jwt.claims', json_build_object('sub', owner, 'role', 'authenticated')::text, true);
  IF (ad_account_fund(100)->>'status') <> 'Ads.too_small' THEN RAISE EXCEPTION 'TEST min fund'; END IF;
  r := ad_account_fund(1000);
  SELECT users_balance_amount INTO w1 FROM personal.users_balance_table WHERE users_id = owner;
  IF r->>'status' <> 'Ads.funded' OR (r->>'balance')::numeric <> 1000 OR w0 - w1 <> 1000 THEN RAISE EXCEPTION 'TEST fund % wallet % -> %', r, w0, w1; END IF;
  -- an 18+ rewarded advert at 10 a view; a bid under 10 is refused; a non-https link is refused
  IF (advert_my_save('{"title":"Our new game","category":"game","pricing":"view","bid":5}')->>'status') <> 'Ads.bid_too_low' THEN RAISE EXCEPTION 'TEST min bid'; END IF;
  IF (advert_my_save('{"title":"x","category":"game","pricing":"view","bid":10,"link_url":"http://x.com"}')->>'status') <> 'Ads.bad_request' THEN RAISE EXCEPTION 'TEST https'; END IF;
  r := advert_my_save('{"title":"Our new game","body":"Play it free","category":"game","pricing":"view","bid":10,"min_age":18,"link_url":"https://example.com"}');
  c := (r->>'campaign_id')::uuid;
  IF r->>'review_status' <> 'waiting' THEN RAISE EXCEPTION 'TEST not waiting'; END IF;
  -- not shown before it is checked
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v18, 'role', 'authenticated')::text, true);
  IF EXISTS (SELECT 1 FROM advert_campaign_table WHERE campaign_id = c AND review_status = 'approved') THEN RAISE EXCEPTION 'TEST approved early'; END IF;
  r := advert_next('rewarded');
  IF r->>'campaign_id' = c::text THEN RAISE EXCEPTION 'TEST shown before review'; END IF;
  -- approved: the adult sees it and is paid 6; the owner is charged 10; 4 goes to Academix
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  IF (advert_review(c, 'rejected')->>'status') <> 'Advert.bad_request' THEN RAISE EXCEPTION 'TEST reject needs reason'; END IF;
  PERFORM advert_review(c, 'approved');
  UPDATE advert_campaign_table SET status = 'paused' WHERE owner_id IS NULL;     -- only this advert competes in the test
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v18, 'role', 'authenticated')::text, true);
  r := advert_next('rewarded');
  IF r->>'campaign_id' IS DISTINCT FROM c::text OR (r->>'reward')::numeric <> 6 THEN RAISE EXCEPTION 'TEST adult not shown %', r; END IF;
  v := (r->>'view_id')::uuid;
  UPDATE advert_view_table SET shown_at = now() - interval '16 seconds' WHERE view_id = v;
  r := advert_complete(v);
  IF r->>'status' <> 'Advert.paid' OR (r->>'reward')::numeric <> 6 THEN RAISE EXCEPTION 'TEST paid %', r; END IF;
  IF (SELECT balance FROM ad_account_table WHERE users_id = owner) <> 990 THEN RAISE EXCEPTION 'TEST owner charged'; END IF;
  IF NOT EXISTS (SELECT 1 FROM wallet_ledger_table WHERE method_checker = 'advert' AND our_profit_amount = 4) THEN RAISE EXCEPTION 'TEST books'; END IF;
  -- the 13-year-old never sees an 18+ advert; the owner never sees their own
  PERFORM set_config('request.jwt.claims', json_build_object('sub', kid, 'role', 'authenticated')::text, true);
  IF advert_next('rewarded')->>'campaign_id' = c::text THEN RAISE EXCEPTION 'TEST child shown 18+'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', owner, 'role', 'authenticated')::text, true);
  IF advert_next('rewarded')->>'campaign_id' = c::text THEN RAISE EXCEPTION 'TEST owner shown own'; END IF;
  -- a pay-per-tap banner at 20: the first tap charges, the second does not
  r := advert_my_save('{"title":"Visit our shop","category":"product","pricing":"tap","bid":20,"placement":"home_banner","link_url":"https://example.com/shop"}');
  ct := (r->>'campaign_id')::uuid;
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  PERFORM advert_review(ct, 'approved');
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v18, 'role', 'authenticated')::text, true);
  r := advert_next('home_banner');
  IF r->>'campaign_id' IS DISTINCT FROM ct::text THEN RAISE EXCEPTION 'TEST banner %', r; END IF;
  PERFORM advert_click((r->>'view_id')::uuid); PERFORM advert_click((r->>'view_id')::uuid);
  IF (SELECT balance FROM ad_account_table WHERE users_id = owner) <> 970 THEN RAISE EXCEPTION 'TEST tap charge'; END IF;
  -- five reports send it back for checking
  FOR rep IN SELECT users_id FROM users_table WHERE users_id NOT IN (owner) ORDER BY users_id LIMIT 5 LOOP
    INSERT INTO advert_view_table (campaign_id, users_id, placement) VALUES (ct, rep, 'home_banner') RETURNING view_id INTO v;
    PERFORM set_config('request.jwt.claims', json_build_object('sub', rep, 'role', 'authenticated')::text, true);
    PERFORM advert_report(v, 'Misleading');
  END LOOP;
  IF (SELECT review_status FROM advert_campaign_table WHERE campaign_id = ct) <> 'waiting' THEN RAISE EXCEPTION 'TEST reports did not pause'; END IF;
  -- a content change goes back for checking; the owner takes the rest back to the wallet at once
  PERFORM set_config('request.jwt.claims', json_build_object('sub', owner, 'role', 'authenticated')::text, true);
  r := advert_my_save(jsonb_build_object('campaign_id', c, 'title', 'Our new game, now with friends', 'body', 'Play it free', 'category', 'game', 'pricing', 'view', 'bid', 12, 'min_age', 18, 'link_url', 'https://example.com'));
  IF r->>'review_status' <> 'waiting' THEN RAISE EXCEPTION 'TEST change not re-checked'; END IF;
  r := ad_account_return();
  SELECT users_balance_amount INTO w1 FROM personal.users_balance_table WHERE users_id = owner;
  IF r->>'status' <> 'Ads.returned' OR (r->>'amount')::numeric <> 970 OR w0 - w1 <> 30 THEN RAISE EXCEPTION 'TEST return % wallet % -> %', r, w0, w1; END IF;
  r := ad_dashboard();
  IF jsonb_array_length(r->'adverts') <> 2 OR (r->'account'->>'spent_total')::numeric <> 30 THEN RAISE EXCEPTION 'TEST dashboard %', r->'account'; END IF;
  BEGIN DELETE FROM ad_account_ledger_table WHERE users_id = owner; RAISE EXCEPTION 'TEST ad ledger delete allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM LIKE 'TEST%' THEN RAISE; END IF; END;
  RAISE EXCEPTION 'DRYRUN_OK wallet 1000 -> advert balance; checked before live; adult paid 6, owner charged 10, books +4; child and owner never see it; tap 20 once; 5 reports re-check; change re-check; 970 back to wallet; dashboard; ledger append-only';
END $t$;
ROLLBACK;
