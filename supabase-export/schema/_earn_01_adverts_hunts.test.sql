BEGIN;

INSERT INTO public.platform_config_table (config_key, config_value, config_note) VALUES
  ('advert_rewarded_daily', '5', 'Rewarded adverts a player can be paid for in a day (_earn_01).'),
  ('hunt_wrong_per_hour', '10', 'Wrong hunt codes a player may try in an hour before waiting (_earn_01).')
ON CONFLICT (config_key) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.advert_campaign_table (
  campaign_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  advertiser text NOT NULL,
  title text NOT NULL,
  body text,
  image_url text,
  link_url text,
  cta text,
  placement text NOT NULL CHECK (placement IN ('rewarded', 'home_banner', 'tonight_sponsor', 'between_rounds')),
  view_seconds int NOT NULL DEFAULT 15 CHECK (view_seconds BETWEEN 5 AND 60),
  reward_per_view numeric NOT NULL DEFAULT 10 CHECK (reward_per_view >= 0),
  per_user_daily int NOT NULL DEFAULT 3 CHECK (per_user_daily BETWEEN 1 AND 50),
  paid_total numeric NOT NULL DEFAULT 0,
  viewer_budget numeric NOT NULL DEFAULT 0,
  viewer_spent numeric NOT NULL DEFAULT 0,
  starts_at timestamptz NOT NULL DEFAULT now(),
  ends_at timestamptz,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'live', 'paused', 'ended')),
  created_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.advert_view_table (
  view_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_id uuid NOT NULL REFERENCES public.advert_campaign_table(campaign_id) ON DELETE CASCADE,
  users_id uuid NOT NULL,
  placement text NOT NULL,
  shown_at timestamptz NOT NULL DEFAULT now(),
  clicked_at timestamptz,
  completed_at timestamptz,
  reward numeric,
  redeem_code_id uuid
);
CREATE INDEX IF NOT EXISTS advert_view_user_idx ON public.advert_view_table (users_id, shown_at DESC);
CREATE INDEX IF NOT EXISTS advert_view_campaign_idx ON public.advert_view_table (campaign_id, shown_at DESC);

CREATE TABLE IF NOT EXISTS public.hunt_table (
  hunt_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL,
  description text,
  sponsor text,
  image_url text,
  budget numeric NOT NULL DEFAULT 0,
  spent numeric NOT NULL DEFAULT 0,
  starts_at timestamptz NOT NULL DEFAULT now(),
  ends_at timestamptz,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'live', 'paused', 'ended')),
  created_by uuid, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.hunt_code_table (
  hunt_code_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  hunt_id uuid NOT NULL REFERENCES public.hunt_table(hunt_id) ON DELETE CASCADE,
  code_hash text NOT NULL UNIQUE,
  hint text NOT NULL,
  reward numeric NOT NULL CHECK (reward > 0),
  max_finds int NOT NULL DEFAULT 100 CHECK (max_finds > 0),
  finds int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS public.hunt_find_table (
  hunt_code_id uuid NOT NULL REFERENCES public.hunt_code_table(hunt_code_id) ON DELETE CASCADE,
  users_id uuid NOT NULL,
  reward numeric NOT NULL,
  redeem_code_id uuid,
  found_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (hunt_code_id, users_id)
);
CREATE TABLE IF NOT EXISTS public.hunt_guess_table (
  users_id uuid NOT NULL,
  guessed_at timestamptz NOT NULL DEFAULT now(),
  ok boolean NOT NULL
);
CREATE INDEX IF NOT EXISTS hunt_guess_user_idx ON public.hunt_guess_table (users_id, guessed_at DESC);
ALTER TABLE public.advert_campaign_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.advert_view_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hunt_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hunt_code_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hunt_find_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hunt_guess_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.advert_campaign_table, public.advert_view_table, public.hunt_table, public.hunt_code_table,
  public.hunt_find_table, public.hunt_guess_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public._hunt_hash(p_code text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$
  SELECT md5('academix-hunt:' || upper(regexp_replace(coalesce(p_code, ''), '\s', '', 'g')))
$f$;
CREATE OR REPLACE FUNCTION public._can_earn(p_user uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  SELECT EXISTS (SELECT 1 FROM users_table WHERE users_id = p_user AND coalesce(trim(users_phone), '') <> '')
$f$;

-- ── Adverts: players ────────────────────────────────────────────────────────────────────────────────────────────
-- The next advert for a placement: live, in its dates, under the player's daily count for it, and for rewarded ones
-- with budget left for one more view. The view is recorded now; its id is the ticket to complete or tap it.
CREATE OR REPLACE FUNCTION public.advert_next(p_placement text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_user uuid := auth.uid(); c advert_campaign_table; v_view uuid; v_day timestamptz := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos';
        v_paid_today int; v_cap int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_rewarded_daily')::int, 5);
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Advert.not_signed_in'); END IF;
  IF p_placement NOT IN ('rewarded', 'home_banner', 'tonight_sponsor', 'between_rounds') THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  IF p_placement = 'rewarded' THEN
    SELECT count(*) INTO v_paid_today FROM advert_view_table WHERE users_id = v_user AND completed_at >= v_day AND reward > 0;
    IF v_paid_today >= v_cap THEN RETURN jsonb_build_object('status', 'Advert.daily_done', 'cap', v_cap); END IF;
  END IF;
  SELECT * INTO c FROM advert_campaign_table a
   WHERE a.status = 'live' AND a.placement = p_placement AND a.starts_at <= now() AND (a.ends_at IS NULL OR a.ends_at > now())
     AND (p_placement <> 'rewarded' OR a.viewer_budget - a.viewer_spent >= a.reward_per_view)
     AND (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.users_id = v_user AND v.shown_at >= v_day) < a.per_user_daily
   ORDER BY (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = a.campaign_id AND v.users_id = v_user AND v.shown_at >= v_day), random()
   LIMIT 1;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.none'); END IF;
  INSERT INTO advert_view_table (campaign_id, users_id, placement) VALUES (c.campaign_id, v_user, p_placement) RETURNING view_id INTO v_view;
  RETURN jsonb_build_object('status', 'Advert.ok', 'view_id', v_view, 'advertiser', c.advertiser, 'title', c.title, 'body', c.body,
    'image_url', c.image_url, 'link_url', c.link_url, 'cta', c.cta, 'view_seconds', c.view_seconds,
    'reward', CASE WHEN p_placement = 'rewarded' THEN c.reward_per_view ELSE 0 END,
    'paid_today', coalesce(v_paid_today, 0), 'cap', v_cap, 'can_earn', public._can_earn(v_user));
END $f$;

-- A rewarded advert watched to the end: paid once, after its full length by the server clock, within the cap and budget.
CREATE OR REPLACE FUNCTION public.advert_complete(p_view uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_user uuid := auth.uid(); v advert_view_table; c advert_campaign_table; v_code jsonb; v_day timestamptz := date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos';
        v_cap int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_rewarded_daily')::int, 5);
BEGIN
  SELECT * INTO v FROM advert_view_table WHERE view_id = p_view AND users_id = v_user FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  IF v.completed_at IS NOT NULL THEN RETURN jsonb_build_object('status', 'Advert.already'); END IF;
  SELECT * INTO c FROM advert_campaign_table WHERE campaign_id = v.campaign_id FOR UPDATE;
  IF now() < v.shown_at + make_interval(secs => c.view_seconds) THEN RETURN jsonb_build_object('status', 'Advert.too_soon'); END IF;
  IF now() > v.shown_at + interval '1 hour' THEN RETURN jsonb_build_object('status', 'Advert.expired'); END IF;
  IF v.placement <> 'rewarded' OR c.reward_per_view <= 0 THEN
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
END $f$;

CREATE OR REPLACE FUNCTION public.advert_click(p_view uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_link text;
BEGIN
  UPDATE advert_view_table v SET clicked_at = coalesce(v.clicked_at, now()) WHERE v.view_id = p_view AND v.users_id = auth.uid();
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  SELECT c.link_url INTO v_link FROM advert_campaign_table c JOIN advert_view_table v ON v.campaign_id = c.campaign_id WHERE v.view_id = p_view;
  RETURN jsonb_build_object('status', 'Advert.ok', 'link_url', v_link);
END $f$;

-- ── Adverts: administrators ─────────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.advert_campaign_save(p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_id uuid := nullif(p->>'campaign_id', '')::uuid;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  IF coalesce(trim(p->>'advertiser'), '') = '' OR coalesce(trim(p->>'title'), '') = '' OR coalesce(p->>'placement', '') NOT IN ('rewarded', 'home_banner', 'tonight_sponsor', 'between_rounds') THEN
    RETURN jsonb_build_object('status', 'Advert.bad_request');
  END IF;
  IF v_id IS NULL THEN
    INSERT INTO advert_campaign_table (advertiser, title, body, image_url, link_url, cta, placement, view_seconds, reward_per_view, per_user_daily, starts_at, ends_at, status, created_by)
    VALUES (trim(p->>'advertiser'), trim(p->>'title'), p->>'body', p->>'image_url', p->>'link_url', p->>'cta', p->>'placement',
            coalesce((p->>'view_seconds')::int, 15), coalesce((p->>'reward_per_view')::numeric, 10), coalesce((p->>'per_user_daily')::int, 3),
            coalesce((p->>'starts_at')::timestamptz, now()), (p->>'ends_at')::timestamptz, coalesce(p->>'status', 'draft'), auth.uid())
    RETURNING campaign_id INTO v_id;
  ELSE
    UPDATE advert_campaign_table SET advertiser = trim(p->>'advertiser'), title = trim(p->>'title'), body = p->>'body', image_url = p->>'image_url',
           link_url = p->>'link_url', cta = p->>'cta', placement = p->>'placement', view_seconds = coalesce((p->>'view_seconds')::int, view_seconds),
           reward_per_view = coalesce((p->>'reward_per_view')::numeric, reward_per_view), per_user_daily = coalesce((p->>'per_user_daily')::int, per_user_daily),
           starts_at = coalesce((p->>'starts_at')::timestamptz, starts_at), ends_at = (p->>'ends_at')::timestamptz, status = coalesce(p->>'status', status), updated_at = now()
     WHERE campaign_id = v_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Advert.not_found'); END IF;
  END IF;
  RETURN jsonb_build_object('status', 'Advert.saved', 'campaign_id', v_id);
END $f$;

-- An advertiser's payment for a campaign: 60% becomes its viewer budget in the advert pot, the 40% cut is income.
CREATE OR REPLACE FUNCTION public.advert_campaign_fund(p_campaign uuid, p_amount numeric, p_note text DEFAULT NULL) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_cut numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_advert_cut')::numeric, 0.40); r jsonb; v_adv text;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  SELECT advertiser INTO v_adv FROM advert_campaign_table WHERE campaign_id = p_campaign FOR UPDATE;
  IF NOT FOUND OR coalesce(p_amount, 0) <= 0 THEN RETURN jsonb_build_object('status', 'Advert.bad_request'); END IF;
  r := public.treasury_fund(p_amount, 'advert', coalesce(p_note, v_adv));
  IF r->>'status' <> 'Treasury.ok' THEN RETURN jsonb_build_object('status', 'Advert.failed'); END IF;
  UPDATE advert_campaign_table SET paid_total = paid_total + p_amount, viewer_budget = viewer_budget + round(p_amount * (1 - v_cut), 2), updated_at = now()
   WHERE campaign_id = p_campaign;
  RETURN jsonb_build_object('status', 'Advert.funded', 'viewer_budget', (SELECT viewer_budget - viewer_spent FROM advert_campaign_table WHERE campaign_id = p_campaign));
END $f$;

CREATE OR REPLACE FUNCTION public.advert_campaigns_admin() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Advert.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Advert.ok', 'campaigns', coalesce((SELECT jsonb_agg(to_jsonb(c) || jsonb_build_object(
      'views', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id),
      'taps', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.clicked_at IS NOT NULL),
      'paid_views', (SELECT count(*) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id AND v.reward > 0),
      'viewers', (SELECT count(DISTINCT users_id) FROM advert_view_table v WHERE v.campaign_id = c.campaign_id)) ORDER BY c.created_at DESC)
    FROM advert_campaign_table c), '[]'::jsonb));
END $f$;

-- ── Hunts: players ──────────────────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.hunt_list() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Hunt.not_signed_in'); END IF;
  RETURN jsonb_build_object('status', 'Hunt.ok', 'can_earn', public._can_earn(v_user), 'hunts', coalesce((SELECT jsonb_agg(jsonb_build_object(
      'hunt_id', h.hunt_id, 'title', h.title, 'description', h.description, 'sponsor', h.sponsor, 'image_url', h.image_url, 'ends_at', h.ends_at,
      'open', h.budget - h.spent > 0,
      'codes', (SELECT jsonb_agg(jsonb_build_object('hint', k.hint, 'reward', k.reward, 'found', EXISTS (SELECT 1 FROM hunt_find_table f WHERE f.hunt_code_id = k.hunt_code_id AND f.users_id = v_user),
                  'left', GREATEST(k.max_finds - k.finds, 0)) ORDER BY k.created_at) FROM hunt_code_table k WHERE k.hunt_id = h.hunt_id),
      'found', (SELECT count(*) FROM hunt_find_table f JOIN hunt_code_table k ON k.hunt_code_id = f.hunt_code_id WHERE k.hunt_id = h.hunt_id AND f.users_id = v_user),
      'total', (SELECT count(*) FROM hunt_code_table k WHERE k.hunt_id = h.hunt_id)) ORDER BY h.ends_at NULLS LAST, h.created_at DESC)
    FROM hunt_table h WHERE h.status = 'live' AND h.starts_at <= now() AND (h.ends_at IS NULL OR h.ends_at > now())), '[]'::jsonb));
END $f$;

CREATE OR REPLACE FUNCTION public.hunt_claim(p_code text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_user uuid := auth.uid(); k hunt_code_table; h hunt_table; v_code jsonb; v_wrong int;
        v_cap int := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'hunt_wrong_per_hour')::int, 10);
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Hunt.not_signed_in'); END IF;
  SELECT count(*) INTO v_wrong FROM hunt_guess_table WHERE users_id = v_user AND NOT ok AND guessed_at > now() - interval '1 hour';
  IF v_wrong >= v_cap THEN RETURN jsonb_build_object('status', 'Hunt.slow_down'); END IF;
  SELECT c.* INTO k FROM hunt_code_table c JOIN hunt_table t ON t.hunt_id = c.hunt_id
   WHERE c.code_hash = public._hunt_hash(p_code) AND t.status = 'live' AND t.starts_at <= now() AND (t.ends_at IS NULL OR t.ends_at > now())
   FOR UPDATE OF c;
  IF NOT FOUND THEN
    INSERT INTO hunt_guess_table (users_id, ok) VALUES (v_user, false);
    RETURN jsonb_build_object('status', 'Hunt.wrong', 'tries_left', GREATEST(v_cap - v_wrong - 1, 0));
  END IF;
  INSERT INTO hunt_guess_table (users_id, ok) VALUES (v_user, true);
  IF EXISTS (SELECT 1 FROM hunt_find_table WHERE hunt_code_id = k.hunt_code_id AND users_id = v_user) THEN RETURN jsonb_build_object('status', 'Hunt.already'); END IF;
  IF NOT public._can_earn(v_user) THEN RETURN jsonb_build_object('status', 'Hunt.phone_needed'); END IF;
  IF k.finds >= k.max_finds THEN RETURN jsonb_build_object('status', 'Hunt.all_found'); END IF;
  SELECT * INTO h FROM hunt_table WHERE hunt_id = k.hunt_id FOR UPDATE;
  IF h.budget - h.spent < k.reward THEN RETURN jsonb_build_object('status', 'Hunt.all_found'); END IF;
  v_code := public._play_credit(v_user, k.reward, 'HUNT', now() + interval '30 days', 'HUNT');
  IF v_code IS NULL THEN RETURN jsonb_build_object('status', 'Hunt.pot_empty'); END IF;
  INSERT INTO hunt_find_table (hunt_code_id, users_id, reward, redeem_code_id) VALUES (k.hunt_code_id, v_user, k.reward, (v_code->>'redeem_code_id')::uuid);
  UPDATE hunt_code_table SET finds = finds + 1 WHERE hunt_code_id = k.hunt_code_id;
  UPDATE hunt_table SET spent = spent + k.reward, updated_at = now() WHERE hunt_id = h.hunt_id;
  RETURN jsonb_build_object('status', 'Hunt.found', 'reward', k.reward, 'hunt', h.title, 'hint', k.hint);
END $f$;

-- ── Hunts: administrators ───────────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.hunt_save(p jsonb) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_id uuid := nullif(p->>'hunt_id', '')::uuid;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Hunt.not_allowed'); END IF;
  IF coalesce(trim(p->>'title'), '') = '' THEN RETURN jsonb_build_object('status', 'Hunt.bad_request'); END IF;
  IF v_id IS NULL THEN
    INSERT INTO hunt_table (title, description, sponsor, image_url, starts_at, ends_at, status, created_by)
    VALUES (trim(p->>'title'), p->>'description', p->>'sponsor', p->>'image_url', coalesce((p->>'starts_at')::timestamptz, now()), (p->>'ends_at')::timestamptz,
            coalesce(p->>'status', 'draft'), auth.uid()) RETURNING hunt_id INTO v_id;
  ELSE
    UPDATE hunt_table SET title = trim(p->>'title'), description = p->>'description', sponsor = p->>'sponsor', image_url = p->>'image_url',
           starts_at = coalesce((p->>'starts_at')::timestamptz, starts_at), ends_at = (p->>'ends_at')::timestamptz, status = coalesce(p->>'status', status), updated_at = now()
     WHERE hunt_id = v_id;
    IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Hunt.not_found'); END IF;
  END IF;
  RETURN jsonb_build_object('status', 'Hunt.saved', 'hunt_id', v_id);
END $f$;

CREATE OR REPLACE FUNCTION public.hunt_code_add(p_hunt uuid, p_code text, p_hint text, p_reward numeric, p_max_finds int DEFAULT 100) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Hunt.not_allowed'); END IF;
  IF length(regexp_replace(coalesce(p_code, ''), '\s', '', 'g')) < 5 OR coalesce(trim(p_hint), '') = '' OR coalesce(p_reward, 0) <= 0 OR coalesce(p_max_finds, 0) <= 0
     OR NOT EXISTS (SELECT 1 FROM hunt_table WHERE hunt_id = p_hunt) THEN
    RETURN jsonb_build_object('status', 'Hunt.bad_request');
  END IF;
  INSERT INTO hunt_code_table (hunt_id, code_hash, hint, reward, max_finds) VALUES (p_hunt, public._hunt_hash(p_code), trim(p_hint), p_reward, p_max_finds);
  RETURN jsonb_build_object('status', 'Hunt.code_added');
EXCEPTION WHEN unique_violation THEN RETURN jsonb_build_object('status', 'Hunt.code_taken');
END $f$;

-- Money for a hunt: into the hunt pot, and the hunt's own budget.
CREATE OR REPLACE FUNCTION public.hunt_fund(p_hunt uuid, p_amount numeric, p_source text, p_note text DEFAULT NULL) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE r jsonb; v_title text;
BEGIN
  IF auth.role() <> 'service_role' AND NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Hunt.not_allowed'); END IF;
  SELECT title INTO v_title FROM hunt_table WHERE hunt_id = p_hunt FOR UPDATE;
  IF NOT FOUND OR coalesce(p_amount, 0) <= 0 OR p_source NOT IN ('sponsor', 'owner') THEN RETURN jsonb_build_object('status', 'Hunt.bad_request'); END IF;
  r := public.treasury_fund(p_amount, p_source, coalesce(p_note, v_title), 'hunt');
  IF r->>'status' <> 'Treasury.ok' THEN RETURN jsonb_build_object('status', 'Hunt.failed'); END IF;
  UPDATE hunt_table SET budget = budget + p_amount, updated_at = now() WHERE hunt_id = p_hunt;
  RETURN jsonb_build_object('status', 'Hunt.funded', 'left', (SELECT budget - spent FROM hunt_table WHERE hunt_id = p_hunt));
END $f$;

CREATE OR REPLACE FUNCTION public.hunts_admin() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Hunt.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Hunt.ok', 'hunts', coalesce((SELECT jsonb_agg(to_jsonb(h) || jsonb_build_object(
      'codes', (SELECT coalesce(jsonb_agg(jsonb_build_object('hint', k.hint, 'reward', k.reward, 'max_finds', k.max_finds, 'finds', k.finds) ORDER BY k.created_at), '[]'::jsonb)
                FROM hunt_code_table k WHERE k.hunt_id = h.hunt_id),
      'players', (SELECT count(DISTINCT f.users_id) FROM hunt_find_table f JOIN hunt_code_table k ON k.hunt_code_id = f.hunt_code_id WHERE k.hunt_id = h.hunt_id)) ORDER BY h.created_at DESC)
    FROM hunt_table h), '[]'::jsonb));
END $f$;

REVOKE ALL ON FUNCTION public._can_earn(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.advert_next(text), public.advert_complete(uuid), public.advert_click(uuid), public.hunt_list(), public.hunt_claim(text),
  public.advert_campaign_save(jsonb), public.advert_campaign_fund(uuid, numeric, text), public.advert_campaigns_admin(),
  public.hunt_save(jsonb), public.hunt_code_add(uuid, text, text, numeric, int), public.hunt_fund(uuid, numeric, text, text), public.hunts_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.advert_next(text), public.advert_complete(uuid), public.advert_click(uuid), public.hunt_list(), public.hunt_claim(text),
  public.advert_campaign_save(jsonb), public.advert_campaign_fund(uuid, numeric, text), public.advert_campaigns_admin(),
  public.hunt_save(jsonb), public.hunt_code_add(uuid, text, text, numeric, int), public.hunt_fund(uuid, numeric, text, text), public.hunts_admin() TO authenticated, service_role;

DO $t$ DECLARE u uuid; u2 uuid; u3 uuid; c uuid; h uuid; r jsonb; v uuid; i int;
BEGIN
  SELECT users_id INTO u FROM users_table ORDER BY users_id LIMIT 1;
  SELECT users_id INTO u2 FROM users_table WHERE users_id <> u ORDER BY users_id LIMIT 1;
  SELECT users_id INTO u3 FROM users_table WHERE users_id NOT IN (u, u2) ORDER BY users_id LIMIT 1;
  UPDATE users_table SET users_phone = coalesce(nullif(users_phone, ''), '+2348000000000') WHERE users_id IN (u, u2, u3);
  -- an administrator (service role here) sets up and pays for a rewarded campaign
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  r := advert_campaign_save('{"advertiser":"Test Foods","title":"Taste the new pack","placement":"rewarded","view_seconds":15,"reward_per_view":10,"per_user_daily":3,"status":"live"}');
  c := (r->>'campaign_id')::uuid;
  r := advert_campaign_fund(c, 1000, 'test');
  IF (r->>'viewer_budget')::numeric <> 600 OR _credit_pot_left('advert') < 600 THEN RAISE EXCEPTION 'TEST campaign fund %', r; END IF;
  -- a player is shown it, cannot be paid before 15 seconds, is paid after
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  r := advert_next('rewarded');
  IF r->>'status' <> 'Advert.ok' OR (r->>'reward')::numeric <> 10 THEN RAISE EXCEPTION 'TEST next %', r; END IF;
  v := (r->>'view_id')::uuid;
  IF advert_complete(v)->>'status' <> 'Advert.too_soon' THEN RAISE EXCEPTION 'TEST paid too soon'; END IF;
  UPDATE advert_view_table SET shown_at = now() - interval '16 seconds' WHERE view_id = v;
  r := advert_complete(v);
  IF r->>'status' <> 'Advert.paid' THEN RAISE EXCEPTION 'TEST complete %', r; END IF;
  IF advert_complete(v)->>'status' <> 'Advert.already' THEN RAISE EXCEPTION 'TEST paid twice'; END IF;
  IF (SELECT viewer_spent FROM advert_campaign_table WHERE campaign_id = c) <> 10 THEN RAISE EXCEPTION 'TEST campaign spent'; END IF;
  -- the campaign's per-player daily count (3 shows) stops a fourth show today
  PERFORM advert_next('rewarded'); PERFORM advert_next('rewarded');
  IF advert_next('rewarded')->>'status' <> 'Advert.none' THEN RAISE EXCEPTION 'TEST per-user daily'; END IF;
  -- a view of another player cannot be completed by this one
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  IF advert_complete(v)->>'status' <> 'Advert.not_found' THEN RAISE EXCEPTION 'TEST someone else completed a view'; END IF;
  -- a sponsor funds a hunt with one code: 2 finds of 50
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  h := (hunt_save('{"title":"Lagos Christmas hunt","sponsor":"Test Foods","status":"live"}')->>'hunt_id')::uuid;
  IF hunt_fund(h, 500, 'sponsor')->>'status' <> 'Hunt.funded' THEN RAISE EXCEPTION 'TEST hunt fund'; END IF;
  IF hunt_code_add(h, 'XMAS LAGOS', 'On our Instagram post of 24 December', 50, 2)->>'status' <> 'Hunt.code_added' THEN RAISE EXCEPTION 'TEST code'; END IF;
  IF hunt_code_add(h, 'xmaslagos', 'again', 50, 2)->>'status' <> 'Hunt.code_taken' THEN RAISE EXCEPTION 'TEST code dup'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  IF hunt_claim('WRONG1')->>'status' <> 'Hunt.wrong' THEN RAISE EXCEPTION 'TEST wrong'; END IF;
  r := hunt_claim(' xmas lagos ');
  IF r->>'status' <> 'Hunt.found' OR (r->>'reward')::numeric <> 50 THEN RAISE EXCEPTION 'TEST found %', r; END IF;
  IF hunt_claim('XMASLAGOS')->>'status' <> 'Hunt.already' THEN RAISE EXCEPTION 'TEST found twice'; END IF;
  r := hunt_list();
  IF (r->'hunts'->0->>'found')::int <> 1 OR r::text LIKE '%XMAS%' THEN RAISE EXCEPTION 'TEST list leaks or miscounts %', r; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  IF hunt_claim('XMASLAGOS')->>'status' <> 'Hunt.found' THEN RAISE EXCEPTION 'TEST second finder'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u3, 'role', 'authenticated')::text, true);
  IF hunt_claim('XMASLAGOS')->>'status' <> 'Hunt.all_found' THEN RAISE EXCEPTION 'TEST max finds'; END IF;
  -- wrong guesses are capped at 10 an hour
  FOR i IN 1..10 LOOP PERFORM hunt_claim('NOPE' || i); END LOOP;
  IF hunt_claim('XMASLAGOS')->>'status' <> 'Hunt.slow_down' THEN RAISE EXCEPTION 'TEST guess cap'; END IF;
  IF (SELECT spent FROM hunt_table WHERE hunt_id = h) <> 100 THEN RAISE EXCEPTION 'TEST hunt spent'; END IF;
  -- no phone, no earning
  UPDATE users_table SET users_phone = '' WHERE users_id = u2;
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  PERFORM hunt_code_add(h, 'SECOND CODE', 'In Today''s fact', 20, 5);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  IF hunt_claim('SECONDCODE')->>'status' <> 'Hunt.phone_needed' THEN RAISE EXCEPTION 'TEST phone'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK campaign 1000 -> 600 viewer budget; rewarded view paid only after 15 s, once, own view only; per-player daily stop; hunt code (spaces, case) found by 2 then all found; list hides codes; 10 wrong/hour cap; phone needed';
END $t$;
ROLLBACK;
