-- Schema: public
-- Project: iewqfmkngcgayxbbnpiz  (read-only mirror via Management API)
-- NOTE: functions live in ../functions/public/*.sql

CREATE SCHEMA IF NOT EXISTS public;

-- ============================================================
-- ENUM TYPES
-- ============================================================

CREATE TYPE public."Pools" AS ENUM ('created', 'open');

-- ============================================================
-- SEQUENCES
-- ============================================================

CREATE SEQUENCE IF NOT EXISTS public.external_transaction_ref_seq;

CREATE SEQUENCE IF NOT EXISTS public.feed_event_table_event_id_seq;

CREATE SEQUENCE IF NOT EXISTS public.help_look_table_look_id_seq;

CREATE SEQUENCE IF NOT EXISTS public.help_status_table_status_id_seq;

CREATE SEQUENCE IF NOT EXISTS public.internal_transaction_ref_seq;

CREATE SEQUENCE IF NOT EXISTS public.picture_desk_table_choice_id_seq;

CREATE SEQUENCE IF NOT EXISTS public.security_audit_log_audit_id_seq;

CREATE SEQUENCE IF NOT EXISTS public.sort_id_counter;

CREATE SEQUENCE IF NOT EXISTS public.staff_change_table_staff_change_id_seq;

CREATE SEQUENCE IF NOT EXISTS public.tell_us_line_table_line_id_seq;

CREATE SEQUENCE IF NOT EXISTS public.tell_us_table_tell_no_seq;

-- ============================================================
-- TABLES
-- ============================================================

CREATE TABLE public._earned_roles_migration (
  key text NOT NULL,
  value jsonb
);

CREATE TABLE public._unused_category_group_table (
  category_group_id uuid NOT NULL DEFAULT gen_random_uuid(),
  category_group_created_at text NOT NULL DEFAULT now(),
  category_group_visible boolean NOT NULL DEFAULT true,
  category_group_updated_at text NOT NULL DEFAULT now(),
  sort_updated_id text NOT NULL DEFAULT tsid(),
  sort_created_id text NOT NULL DEFAULT tsid(),
  category_group_identity jsonb NOT NULL,
  category_group_created_by jsonb NOT NULL DEFAULT '{}'::jsonb,
  category_group_reviewed_by jsonb NOT NULL DEFAULT '{}'::jsonb,
  age_control jsonb NOT NULL,
  country_control jsonb NOT NULL,
  language_control jsonb NOT NULL,
  gender_control jsonb NOT NULL,
  approval_status jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE public.achievements_progress_table (
  achievements_progress_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  achievements_id uuid NOT NULL,
  achievements_progress_value jsonb NOT NULL DEFAULT '{}'::jsonb,
  achievements_progress_completed boolean NOT NULL DEFAULT false,
  achievements_progress_updated_at text DEFAULT now(),
  achievements_progress_created_at text NOT NULL DEFAULT now(),
  achievements_progress_rewarded boolean NOT NULL DEFAULT false,
  redeem_code_id uuid,
  achievements_progress_ledger_written boolean NOT NULL DEFAULT false
);

CREATE TABLE public.achievements_table (
  achievements_id uuid NOT NULL DEFAULT gen_random_uuid(),
  achievements_type text NOT NULL,
  reward_id uuid NOT NULL,
  achievements_created_at text NOT NULL DEFAULT now(),
  achievements_requirement jsonb NOT NULL,
  achievements_is_active boolean NOT NULL DEFAULT true,
  sort_created_id bigint NOT NULL,
  achievements_description jsonb NOT NULL,
  achievements_title jsonb NOT NULL,
  language_control_old jsonb,
  country_control_old jsonb,
  achievements_image text,
  language_control jsonb,
  country_control jsonb
);

CREATE TABLE public.ad_account_ledger_table (
  entry_id uuid NOT NULL DEFAULT gen_random_uuid(),
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  users_id uuid NOT NULL,
  kind text NOT NULL,
  amount numeric NOT NULL,
  campaign_id uuid,
  transaction_id uuid,
  note text,
  balance_after numeric NOT NULL
);

CREATE TABLE public.ad_account_table (
  users_id uuid NOT NULL,
  balance numeric NOT NULL DEFAULT 0,
  funded_total numeric NOT NULL DEFAULT 0,
  spent_total numeric NOT NULL DEFAULT 0,
  returned_total numeric NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.advert_campaign_table (
  campaign_id uuid NOT NULL DEFAULT gen_random_uuid(),
  advertiser text NOT NULL,
  title text NOT NULL,
  body text,
  image_url text,
  link_url text,
  cta text,
  placement text NOT NULL,
  view_seconds integer NOT NULL DEFAULT 15,
  reward_per_view numeric NOT NULL DEFAULT 10,
  per_user_daily integer NOT NULL DEFAULT 3,
  paid_total numeric NOT NULL DEFAULT 0,
  viewer_budget numeric NOT NULL DEFAULT 0,
  viewer_spent numeric NOT NULL DEFAULT 0,
  starts_at timestamp with time zone NOT NULL DEFAULT now(),
  ends_at timestamp with time zone,
  status text NOT NULL DEFAULT 'draft'::text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  owner_id uuid,
  category text,
  pricing text NOT NULL DEFAULT 'view'::text,
  bid numeric NOT NULL DEFAULT 0,
  min_age integer NOT NULL DEFAULT 0,
  max_age integer,
  countries uuid[],
  languages uuid[],
  review_status text NOT NULL DEFAULT 'approved'::text,
  review_note text,
  reviewed_by uuid,
  reports integer NOT NULL DEFAULT 0,
  owner_spent numeric NOT NULL DEFAULT 0
);

CREATE TABLE public.advert_report_table (
  campaign_id uuid NOT NULL,
  users_id uuid NOT NULL,
  reason text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.advert_view_table (
  view_id uuid NOT NULL DEFAULT gen_random_uuid(),
  campaign_id uuid NOT NULL,
  users_id uuid NOT NULL,
  placement text NOT NULL,
  shown_at timestamp with time zone NOT NULL DEFAULT now(),
  clicked_at timestamp with time zone,
  completed_at timestamp with time zone,
  reward numeric,
  redeem_code_id uuid,
  charged numeric NOT NULL DEFAULT 0
);

CREATE TABLE public.age_table (
  age_id integer NOT NULL,
  age_visible boolean NOT NULL DEFAULT true,
  age_identity jsonb NOT NULL,
  age_created_at text NOT NULL DEFAULT (now())::text
);

CREATE TABLE public.answer_report_table (
  answer_report_id uuid NOT NULL DEFAULT gen_random_uuid(),
  questions_id uuid NOT NULL,
  users_id uuid NOT NULL,
  pools_id uuid,
  reason text NOT NULL,
  note text,
  locale text,
  report_status text NOT NULL DEFAULT 'open'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  decided_at timestamp with time zone,
  decided_by uuid,
  reward_code_id uuid
);

CREATE TABLE public.backup_run_table (
  at timestamp with time zone NOT NULL DEFAULT now(),
  bytes bigint NOT NULL,
  row_count bigint NOT NULL
);

CREATE TABLE public.balance_clear_table (
  balance_clear_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  had numeric NOT NULL,
  why text NOT NULL,
  at timestamp with time zone NOT NULL DEFAULT now(),
  undone_at timestamp with time zone
);

CREATE TABLE public.challenge_table (
  challenge_id uuid NOT NULL DEFAULT gen_random_uuid(),
  challenge_visible boolean NOT NULL DEFAULT true,
  challenge_min_participants bigint NOT NULL,
  challenge_points bigint NOT NULL,
  challenge_price numeric NOT NULL,
  challenge_top_share bigint NOT NULL,
  challenge_mid_share bigint NOT NULL,
  challenge_bot_share bigint NOT NULL,
  challenge_created_at text NOT NULL DEFAULT now(),
  challenge_development_charge numeric NOT NULL DEFAULT '20'::numeric,
  challenge_question_count numeric NOT NULL,
  challenge_waiting_time bigint NOT NULL DEFAULT '10'::bigint,
  challenge_extended_time bigint NOT NULL DEFAULT '10'::bigint,
  challenge_starting_time bigint NOT NULL DEFAULT '10'::bigint,
  challenge_max_participants bigint NOT NULL DEFAULT '1'::bigint,
  users_id uuid,
  challenge_identity jsonb NOT NULL,
  challenge_rank bigint NOT NULL,
  game_mode_id uuid NOT NULL,
  challenge_role_share jsonb NOT NULL DEFAULT '{}'::jsonb,
  challenge_creator_share numeric NOT NULL DEFAULT '10'::numeric,
  challenge_reviewer_share numeric NOT NULL DEFAULT '10'::numeric,
  challenge_overhead_time bigint NOT NULL DEFAULT '30'::bigint,
  challenge_key text,
  challenge_ladder numeric,
  challenge_maker_percent jsonb,
  challenge_prizes_from timestamp with time zone,
  challenge_prizes_before jsonb
);

CREATE TABLE public.client_error_table (
  error_day date NOT NULL DEFAULT ((now() AT TIME ZONE 'Africa/Lagos'::text))::date,
  app text NOT NULL,
  fingerprint text NOT NULL,
  app_version text NOT NULL DEFAULT ''::text,
  place text NOT NULL DEFAULT ''::text,
  message text NOT NULL,
  stack text NOT NULL DEFAULT ''::text,
  device text NOT NULL DEFAULT ''::text,
  times integer NOT NULL DEFAULT 1,
  people text[] NOT NULL DEFAULT '{}'::text[],
  first_at timestamp with time zone NOT NULL DEFAULT now(),
  last_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.content_translation_table (
  translation_id uuid NOT NULL DEFAULT gen_random_uuid(),
  kind text NOT NULL,
  content_id uuid NOT NULL,
  topics_id uuid,
  from_code text NOT NULL,
  into_code text NOT NULL,
  users_id uuid NOT NULL,
  state text NOT NULL DEFAULT 'taken'::text,
  words jsonb NOT NULL DEFAULT '{}'::jsonb,
  reason text,
  shown_to uuid[] NOT NULL DEFAULT '{}'::uuid[],
  checked_by uuid,
  taken_at timestamp with time zone NOT NULL DEFAULT now(),
  sent_at timestamp with time zone,
  checked_at timestamp with time zone
);

CREATE TABLE public.content_translator_table (
  users_id uuid NOT NULL,
  from_code text NOT NULL,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.contributor_earning_table (
  contributor_earning_id uuid NOT NULL DEFAULT gen_random_uuid(),
  pools_id uuid NOT NULL,
  users_id uuid NOT NULL,
  amount numeric NOT NULL,
  creator_amount numeric,
  reviewer_amount numeric,
  transaction_id uuid,
  backfilled boolean NOT NULL DEFAULT false,
  created timestamp with time zone NOT NULL DEFAULT now(),
  translator_amount numeric,
  writer_amount numeric
);

CREATE TABLE public.count_roll_table (
  one boolean NOT NULL DEFAULT true,
  seen text,
  rolled_at timestamp with time zone
);

CREATE TABLE public.country_table (
  country_id uuid NOT NULL DEFAULT gen_random_uuid(),
  country_created_at timestamp with time zone DEFAULT now(),
  country_phone_digit numeric NOT NULL,
  country_phone_code text NOT NULL,
  country_two_iso_code text NOT NULL,
  country_three_iso_code text NOT NULL,
  country_visible boolean NOT NULL DEFAULT true,
  country_identity jsonb NOT NULL,
  country_image text
);

CREATE TABLE public.credit_pot_table (
  pot text NOT NULL,
  balance numeric NOT NULL DEFAULT 0,
  funded_total numeric NOT NULL DEFAULT 0,
  given_total numeric NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.credit_treasury_ledger_table (
  entry_id uuid NOT NULL DEFAULT gen_random_uuid(),
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  kind text NOT NULL,
  source text,
  amount numeric NOT NULL,
  redeem_code_id uuid,
  pools_id uuid,
  users_id uuid,
  note text,
  available_after numeric NOT NULL,
  outstanding_after numeric NOT NULL,
  pot text
);

CREATE TABLE public.credit_treasury_table (
  currency text NOT NULL DEFAULT 'ADC'::text,
  available numeric NOT NULL DEFAULT 0,
  outstanding numeric NOT NULL DEFAULT 0,
  waiting numeric NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.daily_fact_table (
  daily_fact_id uuid NOT NULL DEFAULT gen_random_uuid(),
  daily_fact_number integer NOT NULL,
  daily_fact_identity jsonb NOT NULL,
  daily_fact_topic jsonb NOT NULL DEFAULT '{}'::jsonb,
  daily_fact_active boolean NOT NULL DEFAULT true,
  daily_fact_created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.daily_streaks_table (
  daily_streaks_id uuid NOT NULL DEFAULT gen_random_uuid(),
  daily_streaks_created_at text NOT NULL DEFAULT now(),
  users_id uuid NOT NULL,
  daily_streaks_count bigint NOT NULL,
  daily_streaks_reached boolean NOT NULL DEFAULT false,
  streak_date date NOT NULL DEFAULT CURRENT_DATE,
  daily_streaks_awarded numeric NOT NULL DEFAULT 0.0,
  daily_streaks_rewarded boolean NOT NULL DEFAULT false,
  redeem_code_id uuid,
  daily_streaks_ledger_written boolean NOT NULL DEFAULT false
);

CREATE TABLE public.engagement_levels_table (
  engagement_levels_identity jsonb NOT NULL,
  engagement_levels_max_points numeric NOT NULL,
  engagement_levels_badge_url text,
  engagement_levels_created_at text DEFAULT now(),
  engagement_levels_updated_at text DEFAULT now(),
  engagement_levels_id bigint NOT NULL DEFAULT '1'::bigint
);

CREATE TABLE public.features_table (
  features_id uuid NOT NULL DEFAULT gen_random_uuid(),
  features_active boolean NOT NULL DEFAULT true,
  features_created_at timestamp with time zone NOT NULL DEFAULT now(),
  features_checker text NOT NULL,
  features_identity jsonb NOT NULL,
  country_control jsonb NOT NULL,
  language_control jsonb NOT NULL,
  age_control jsonb NOT NULL,
  gender_control jsonb NOT NULL,
  state_control jsonb
);

CREATE TABLE public.feed_event_table (
  event_id bigint NOT NULL,
  share_quiz_id uuid NOT NULL,
  share_question_id uuid,
  kind text NOT NULL,
  n smallint NOT NULL DEFAULT 1
);

CREATE TABLE public.feed_mark_table (
  users_id uuid NOT NULL,
  share_quiz_id uuid NOT NULL,
  kind text NOT NULL,
  state_code text,
  note text,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.feed_quiz_table (
  share_quiz_id uuid NOT NULL,
  feed_topic text NOT NULL,
  locale text NOT NULL,
  scene text NOT NULL,
  beat text NOT NULL,
  maker uuid NOT NULL,
  state_code text,
  published_at timestamp with time zone NOT NULL DEFAULT now(),
  checked_at timestamp with time zone,
  checked_by uuid,
  hidden_at timestamp with time zone,
  hidden_why text,
  shows integer NOT NULL DEFAULT 0,
  answers integer NOT NULL DEFAULT 0,
  skips integer NOT NULL DEFAULT 0,
  likes integer NOT NULL DEFAULT 0,
  saves integer NOT NULL DEFAULT 0,
  shares integer NOT NULL DEFAULT 0,
  plays integer NOT NULL DEFAULT 0,
  finishes integer NOT NULL DEFAULT 0,
  quality numeric NOT NULL DEFAULT 2.5,
  ask_at timestamp with time zone,
  ask_no_at timestamp with time zone,
  subject text,
  style text NOT NULL DEFAULT 'quick'::text
);

CREATE TABLE public.feed_search_table (
  share_quiz_id uuid NOT NULL,
  search_text text NOT NULL
);

CREATE TABLE public.feed_seen_table (
  users_id uuid NOT NULL,
  share_question_id uuid NOT NULL,
  share_quiz_id uuid NOT NULL,
  seen_at timestamp with time zone NOT NULL DEFAULT now(),
  share_option_id uuid,
  was_right boolean,
  answered_at timestamp with time zone
);

CREATE TABLE public.feed_setting_table (
  one boolean NOT NULL DEFAULT true,
  official uuid
);

CREATE TABLE public.feed_subject_taste_table (
  users_id uuid NOT NULL,
  subject text NOT NULL,
  weight numeric NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.feed_taste_table (
  users_id uuid NOT NULL,
  feed_topic text NOT NULL,
  weight numeric NOT NULL DEFAULT 0,
  picked boolean NOT NULL DEFAULT false,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.feed_topic_table (
  feed_topic text NOT NULL,
  names jsonb NOT NULL,
  words text NOT NULL DEFAULT ''::text,
  "position" smallint NOT NULL,
  active boolean NOT NULL DEFAULT true
);

CREATE TABLE public.first_game_table (
  users_id uuid NOT NULL,
  kind text NOT NULL,
  amount numeric NOT NULL,
  redeem_code_id uuid,
  phone text,
  ip text,
  user_agent text,
  claimed_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.flutterwave_customer_table (
  users_id uuid NOT NULL,
  customer_id text NOT NULL,
  email text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.fraud_logs (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  pool_id uuid,
  device_fingerprint text NOT NULL,
  ip_address text NOT NULL,
  user_agent text,
  action text NOT NULL,
  risk_score integer NOT NULL DEFAULT 0,
  allowed boolean NOT NULL DEFAULT true,
  reasons text[],
  metadata jsonb,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.friend_table (
  friend_low uuid NOT NULL,
  friend_high uuid NOT NULL,
  friend_requested_by uuid NOT NULL,
  friend_status text NOT NULL,
  friend_source text NOT NULL,
  friend_created timestamp with time zone NOT NULL DEFAULT now(),
  friend_since timestamp with time zone
);

CREATE TABLE public.game_mode_table (
  game_mode_id uuid NOT NULL DEFAULT gen_random_uuid(),
  game_mode_identity jsonb,
  game_mode_created_at text NOT NULL DEFAULT now(),
  game_mode_checker text
);

CREATE TABLE public.gender_table (
  gender_id text NOT NULL,
  gender_visible boolean NOT NULL DEFAULT true,
  gender_identity jsonb NOT NULL,
  gender_created_at text NOT NULL DEFAULT (now())::text
);

CREATE TABLE public.geo_blocklist (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  block_type text NOT NULL,
  cidr_range cidr,
  country_code text,
  state_code text,
  reason text,
  added_by text,
  active boolean NOT NULL DEFAULT true,
  expires_at timestamp with time zone,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  feature text
);

CREATE TABLE public.gift_claim_table (
  gift_id uuid NOT NULL,
  users_id uuid NOT NULL,
  amount numeric NOT NULL,
  redeem_code_id uuid,
  claimed_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.gift_code_table (
  gift_id uuid NOT NULL DEFAULT gen_random_uuid(),
  sponsor_id uuid NOT NULL,
  code text NOT NULL,
  message text,
  unit numeric NOT NULL,
  max_claims integer NOT NULL,
  claims integer NOT NULL DEFAULT 0,
  min_age integer NOT NULL DEFAULT 0,
  country_id uuid,
  expires_at timestamp with time zone NOT NULL,
  status text NOT NULL DEFAULT 'live'::text,
  fund_tx uuid,
  return_tx uuid,
  returned numeric NOT NULL DEFAULT 0,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  ended_at timestamp with time zone
);

CREATE TABLE public.giveback_table (
  giveback_id uuid NOT NULL DEFAULT gen_random_uuid(),
  giveback_code text NOT NULL,
  giveback_unit_amount numeric NOT NULL,
  giveback_total_usage integer NOT NULL,
  giveback_total_amount numeric DEFAULT (giveback_unit_amount * (giveback_total_usage)::numeric),
  giveback_password text,
  redeem_code_rule_id uuid,
  giveback_identifier text,
  giveback_created_at text NOT NULL DEFAULT now(),
  age_control jsonb NOT NULL DEFAULT '{}'::jsonb,
  country_control jsonb NOT NULL DEFAULT '{}'::jsonb,
  language_control jsonb NOT NULL DEFAULT '{}'::jsonb,
  gender_control jsonb NOT NULL DEFAULT '{}'::jsonb,
  sort_created_id text NOT NULL DEFAULT tsid()
);

CREATE TABLE public.goal_done_table (
  users_id uuid NOT NULL,
  goal_key text NOT NULL,
  period date NOT NULL,
  tier smallint NOT NULL,
  stars integer NOT NULL,
  got_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.goal_table (
  goal_key text NOT NULL,
  kind text NOT NULL,
  slot smallint NOT NULL,
  rank smallint NOT NULL,
  fact text NOT NULL,
  steps integer[] NOT NULL,
  stars integer[] NOT NULL,
  picture text NOT NULL,
  go text NOT NULL DEFAULT ''::text,
  needs_games boolean NOT NULL DEFAULT false,
  secret boolean NOT NULL DEFAULT false,
  words jsonb NOT NULL,
  active boolean NOT NULL DEFAULT true
);

CREATE TABLE public.grow_from_table (
  users_id uuid NOT NULL,
  slug text NOT NULL,
  guest boolean NOT NULL,
  came_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.grow_link_table (
  slug text NOT NULL,
  name text NOT NULL,
  goes text NOT NULL,
  made_by uuid NOT NULL,
  made_at timestamp with time zone NOT NULL DEFAULT now(),
  ended_at timestamp with time zone
);

CREATE TABLE public.grow_open_table (
  slug text NOT NULL,
  day date NOT NULL,
  opens integer NOT NULL DEFAULT 0
);

CREATE TABLE public.grow_play_table (
  play text NOT NULL,
  mode text NOT NULL DEFAULT 'ask'::text,
  per_day integer NOT NULL DEFAULT 200,
  note text,
  changed_by uuid,
  changed_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.grow_run_table (
  run_id uuid NOT NULL DEFAULT gen_random_uuid(),
  play text NOT NULL,
  state text NOT NULL DEFAULT 'waiting'::text,
  people integer NOT NULL,
  held integer NOT NULL,
  by_itself boolean NOT NULL DEFAULT false,
  decided_by uuid,
  decided_at timestamp with time zone,
  made_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.grow_told_table (
  run_id uuid NOT NULL,
  users_id uuid NOT NULL,
  told boolean NOT NULL,
  facts jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE public.guardian_consent_table (
  consent_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  guardian_email text NOT NULL,
  token_hash text NOT NULL,
  status text NOT NULL DEFAULT 'pending'::text,
  guardian_name text,
  locale text NOT NULL DEFAULT 'en'::text,
  requested_at timestamp with time zone NOT NULL DEFAULT now(),
  decided_at timestamp with time zone,
  withdrawn_at timestamp with time zone
);

CREATE TABLE public.help_agent_table (
  users_id uuid NOT NULL,
  shown_name text NOT NULL,
  active boolean NOT NULL DEFAULT true,
  on_duty boolean NOT NULL DEFAULT false,
  seen_at timestamp with time zone,
  added_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.help_article_table (
  slug text NOT NULL,
  topic text NOT NULL,
  goes text NOT NULL DEFAULT ''::text,
  rank integer NOT NULL,
  title jsonb NOT NULL,
  body jsonb NOT NULL,
  live boolean NOT NULL DEFAULT true,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.help_key_table (
  one boolean NOT NULL DEFAULT true,
  topic text NOT NULL DEFAULT ('help-desk:'::text || gen_random_uuid())
);

CREATE TABLE public.help_look_table (
  look_id bigint NOT NULL,
  agent_id uuid NOT NULL,
  users_id uuid NOT NULL,
  tell_id uuid NOT NULL,
  looked_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.help_status_table (
  status_id bigint NOT NULL,
  level text NOT NULL,
  words jsonb NOT NULL,
  started_at timestamp with time zone NOT NULL DEFAULT now(),
  ended_at timestamp with time zone,
  said_by uuid
);

CREATE TABLE public.hunt_code_table (
  hunt_code_id uuid NOT NULL DEFAULT gen_random_uuid(),
  hunt_id uuid NOT NULL,
  code_hash text NOT NULL,
  hint text NOT NULL,
  reward numeric NOT NULL,
  max_finds integer NOT NULL DEFAULT 100,
  finds integer NOT NULL DEFAULT 0,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.hunt_find_table (
  hunt_code_id uuid NOT NULL,
  users_id uuid NOT NULL,
  reward numeric NOT NULL,
  redeem_code_id uuid,
  found_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.hunt_guess_table (
  users_id uuid NOT NULL,
  guessed_at timestamp with time zone NOT NULL DEFAULT now(),
  ok boolean NOT NULL
);

CREATE TABLE public.hunt_table (
  hunt_id uuid NOT NULL DEFAULT gen_random_uuid(),
  title text NOT NULL,
  description text,
  sponsor text,
  image_url text,
  budget numeric NOT NULL DEFAULT 0,
  spent numeric NOT NULL DEFAULT 0,
  starts_at timestamp with time zone NOT NULL DEFAULT now(),
  ends_at timestamp with time zone,
  status text NOT NULL DEFAULT 'draft'::text,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.income_envelope_table (
  envelope text NOT NULL,
  balance numeric NOT NULL DEFAULT 0,
  received_total numeric NOT NULL DEFAULT 0,
  spent_total numeric NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.income_ledger_table (
  entry_id uuid NOT NULL DEFAULT gen_random_uuid(),
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  kind text NOT NULL,
  envelope text NOT NULL,
  amount numeric NOT NULL,
  source text,
  pools_id uuid,
  users_id uuid,
  note text,
  balance_after numeric NOT NULL
);

CREATE TABLE public.invite_bonus_table (
  friend uuid NOT NULL,
  kind text NOT NULL,
  beneficiary uuid NOT NULL,
  amount numeric NOT NULL,
  redeem_code_id uuid,
  created timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.invite_earning_table (
  invite_earning_id uuid NOT NULL DEFAULT gen_random_uuid(),
  pools_id uuid NOT NULL,
  inviter uuid NOT NULL,
  friend uuid NOT NULL,
  charge_part numeric NOT NULL,
  amount numeric NOT NULL,
  transaction_id uuid,
  created timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.ip_geo_cache (
  ip inet NOT NULL,
  country_code text,
  state_code text,
  status text NOT NULL DEFAULT 'pending'::text,
  request_id bigint,
  resolved_at timestamp with time zone,
  requested_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.label_ticket_table (
  ticket_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  questions_id uuid NOT NULL,
  marked_option_id uuid NOT NULL,
  gold boolean NOT NULL,
  answer text,
  issued_at timestamp with time zone NOT NULL DEFAULT now(),
  answered_at timestamp with time zone
);

CREATE TABLE public.label_worker_table (
  users_id uuid NOT NULL,
  answered integer NOT NULL DEFAULT 0,
  gold_seen integer NOT NULL DEFAULT 0,
  gold_right integer NOT NULL DEFAULT 0,
  pending numeric NOT NULL DEFAULT 0,
  paid_total numeric NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.language_table (
  language_id uuid NOT NULL DEFAULT gen_random_uuid(),
  language_created_at timestamp with time zone NOT NULL DEFAULT now(),
  language_code text NOT NULL,
  language_identity jsonb NOT NULL,
  age_control_old jsonb NOT NULL,
  gender_control_old jsonb NOT NULL,
  language_visible boolean NOT NULL DEFAULT true,
  age_control jsonb NOT NULL,
  gender_control jsonb NOT NULL
);

CREATE TABLE public.level_credit_table (
  users_id uuid NOT NULL,
  level integer NOT NULL,
  amount numeric NOT NULL DEFAULT 0,
  redeem_code_id uuid,
  baseline boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.maker_count_table (
  users_id uuid NOT NULL,
  approved integer NOT NULL DEFAULT 0,
  plays integer NOT NULL DEFAULT 0,
  followers integer NOT NULL DEFAULT 0
);

CREATE TABLE public.media_operation_table (
  media_operation_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL DEFAULT gen_random_uuid(),
  media_operation_type text NOT NULL,
  media_operation_created_at text NOT NULL DEFAULT now(),
  media_operation_path text
);

CREATE TABLE public.mission_progress_table (
  mission_progress_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  mission_id uuid NOT NULL,
  mission_progress_value jsonb NOT NULL DEFAULT '{}'::jsonb,
  mission_progress_completed boolean NOT NULL DEFAULT false,
  mission_progress_updated_at text DEFAULT now(),
  mission_progress_created_at text NOT NULL DEFAULT now(),
  mission_progress_rewarded boolean NOT NULL DEFAULT false,
  redeem_code_id uuid,
  mission_progress_ledger_written boolean NOT NULL DEFAULT false
);

CREATE TABLE public.mission_table (
  mission_id uuid NOT NULL DEFAULT gen_random_uuid(),
  mission_type text NOT NULL,
  mission_created_at text NOT NULL DEFAULT now(),
  mission_requirement jsonb NOT NULL,
  reward_id uuid NOT NULL,
  mission_is_active boolean NOT NULL DEFAULT true,
  sort_created_id bigint NOT NULL,
  mission_title jsonb NOT NULL,
  mission_description jsonb NOT NULL,
  country_control_old jsonb,
  language_control_old jsonb,
  mission_image text,
  country_control jsonb NOT NULL,
  language_control jsonb NOT NULL
);

CREATE TABLE public.money_watch_run_table (
  one boolean NOT NULL DEFAULT true,
  ran_at timestamp with time zone NOT NULL
);

CREATE TABLE public.money_watch_table (
  kind text NOT NULL,
  ref text NOT NULL,
  measure numeric NOT NULL DEFAULT 0,
  facts jsonb NOT NULL DEFAULT '{}'::jsonb,
  first_at timestamp with time zone NOT NULL DEFAULT now(),
  last_at timestamp with time zone NOT NULL DEFAULT now(),
  ended_at timestamp with time zone,
  known_at timestamp with time zone,
  known_by uuid,
  known_note text
);

CREATE TABLE public.newsletter_table (
  newsletter_id uuid NOT NULL DEFAULT gen_random_uuid(),
  newsletter_email text NOT NULL,
  newsletter_created_at text NOT NULL DEFAULT now()
);

CREATE TABLE public.notification_table (
  notification_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  kind text NOT NULL,
  facts jsonb NOT NULL DEFAULT '{}'::jsonb,
  once_key text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  read_at timestamp with time zone
);

CREATE TABLE public.open_wait_table (
  users_id uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  told_at timestamp with time zone
);

CREATE TABLE public.option_tracker_table (
  option_tracker_id uuid NOT NULL DEFAULT gen_random_uuid(),
  question_tracker_id uuid NOT NULL,
  options_id uuid NOT NULL,
  option_tracker_created_at text NOT NULL DEFAULT now(),
  option_tracker_identity text
);

CREATE TABLE public.options_table (
  options_id uuid NOT NULL DEFAULT gen_random_uuid(),
  options_is_correct boolean NOT NULL DEFAULT false,
  questions_id uuid NOT NULL,
  options_created_at text NOT NULL DEFAULT now(),
  options_min numeric,
  options_max numeric,
  options_unit text,
  options_identity jsonb NOT NULL,
  options_image text
);

CREATE TABLE public.pairing_flag_table (
  user_a uuid NOT NULL,
  user_b uuid NOT NULL,
  window_end date NOT NULL,
  games integer NOT NULL,
  a_wins integer NOT NULL,
  b_wins integer NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.payment_details_table (
  payment_details_id uuid NOT NULL DEFAULT gen_random_uuid(),
  phone text NOT NULL,
  network text,
  fullname text NOT NULL DEFAULT '''Academix Customer''::text'::text,
  email text NOT NULL DEFAULT 'customer@academix.com'::text,
  country text,
  private_account boolean,
  bank_code text,
  account_number text,
  e_naira boolean,
  direct_debit boolean,
  bank_name text,
  opay boolean
);

CREATE TABLE public.payment_method_table (
  payment_method_id uuid NOT NULL DEFAULT gen_random_uuid(),
  payment_wallet_id uuid NOT NULL,
  payment_method_sell_active boolean NOT NULL DEFAULT true,
  payment_method_buy_active boolean NOT NULL DEFAULT true,
  payment_method_checker text NOT NULL,
  payment_method_created_at text NOT NULL DEFAULT now(),
  payment_method_sell_limit numeric,
  payment_method_buy_limit numeric,
  sort_created_id text NOT NULL DEFAULT tsid(),
  payment_method_identity jsonb NOT NULL,
  payment_method_image text,
  payment_method_buy_multiple boolean NOT NULL DEFAULT true,
  payment_method_sell_multiple boolean NOT NULL DEFAULT true,
  payment_method_network jsonb[] NOT NULL DEFAULT '{}'::jsonb[],
  payment_method_time_out bigint NOT NULL DEFAULT '300'::bigint,
  age_control jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE public.payment_profile_table (
  users_id uuid,
  payment_method_id uuid NOT NULL,
  payment_profile_created_at text NOT NULL DEFAULT now(),
  sort_created_id text NOT NULL DEFAULT tsid(),
  payment_profile_id uuid NOT NULL DEFAULT gen_random_uuid(),
  payment_profile_receiver boolean NOT NULL DEFAULT false,
  payment_profile_sell_active boolean NOT NULL DEFAULT false,
  payment_profile_buy_active boolean NOT NULL DEFAULT false,
  payment_details_id uuid
);

CREATE TABLE public.payment_wallet_table (
  payment_wallet_id uuid NOT NULL DEFAULT gen_random_uuid(),
  payment_wallet_currency text NOT NULL,
  payment_wallet_buy_rate numeric NOT NULL,
  payment_wallet_sell_rate numeric NOT NULL,
  payment_wallet_buy_active boolean NOT NULL DEFAULT true,
  payment_wallet_sell_active boolean NOT NULL DEFAULT true,
  payment_wallet_buy_min numeric NOT NULL,
  payment_wallet_sell_min numeric NOT NULL,
  payment_wallet_created_at text NOT NULL DEFAULT now(),
  payment_wallet_identity text NOT NULL,
  sort_created_id text NOT NULL DEFAULT tsid(),
  payment_wallet_image text,
  payment_wallet_buy_fee numeric NOT NULL DEFAULT '0'::numeric,
  payment_wallet_sell_fee numeric NOT NULL DEFAULT '0'::numeric,
  payment_wallet_buy_rate_type text NOT NULL DEFAULT 'RateType.FEE'::text,
  payment_wallet_sell_rate_type text NOT NULL DEFAULT 'RateType.FEE'::text,
  country_id uuid,
  payment_wallet_updated_at text,
  payment_wallet_buy_max numeric NOT NULL,
  payment_wallet_sell_max numeric NOT NULL,
  payment_wallet_buy_fee_flat numeric NOT NULL DEFAULT 0,
  payment_wallet_sell_fee_flat numeric NOT NULL DEFAULT 0,
  wallet_settlement_hours integer NOT NULL DEFAULT 24
);

CREATE TABLE public.personalized_table (
  personalized_id uuid NOT NULL DEFAULT gen_random_uuid(),
  personalized_created_at text NOT NULL DEFAULT now(),
  users_id uuid NOT NULL,
  topics_id uuid
);

CREATE TABLE public.picture_desk_table (
  choice_id bigint NOT NULL,
  kind text NOT NULL,
  key text NOT NULL,
  picture text,
  beat text,
  set_by uuid NOT NULL,
  set_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.platform_config_table (
  config_key text NOT NULL,
  config_value text NOT NULL,
  config_note text
);

CREATE TABLE public.play_credit_hold_table (
  hold_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  source_code_id uuid NOT NULL,
  entry_code_id uuid NOT NULL,
  amount numeric NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  returned_at timestamp with time zone
);

CREATE TABLE public.play_credit_setting_table (
  users_id uuid NOT NULL,
  auto_use boolean NOT NULL DEFAULT true,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.play_grant_table (
  session_id uuid NOT NULL,
  users_id uuid NOT NULL,
  granted_at timestamp with time zone NOT NULL DEFAULT now(),
  expires_at timestamp with time zone NOT NULL,
  games integer NOT NULL DEFAULT 0,
  spent numeric NOT NULL DEFAULT 0
);

CREATE TABLE public.pools_members_table (
  pools_members_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  pools_id uuid NOT NULL,
  pools_members_created_at text NOT NULL DEFAULT now(),
  pools_members_rank bigint NOT NULL DEFAULT '0'::bigint,
  pools_completed_question_tracker_size bigint NOT NULL DEFAULT '0'::bigint,
  pools_members_price numeric NOT NULL DEFAULT '0'::numeric,
  pools_members_points numeric NOT NULL DEFAULT '0'::numeric,
  redeemable_id uuid,
  transaction_id uuid,
  sort_created_id text NOT NULL DEFAULT tsid(),
  pools_completed_question_tracker_time numeric NOT NULL DEFAULT 0.0,
  pools_members_paid_amount numeric,
  pools_members_category text NOT NULL DEFAULT 'Position.none'::text
);

CREATE TABLE public.pools_question_serve_table (
  pools_question_id uuid NOT NULL,
  users_id uuid NOT NULL,
  served_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
  reveal_after_ms integer NOT NULL,
  revealed_at timestamp with time zone
);

CREATE TABLE public.pools_question_table (
  pools_question_id uuid NOT NULL DEFAULT gen_random_uuid(),
  pools_id uuid NOT NULL,
  questions_id uuid NOT NULL,
  pools_question_created_at text NOT NULL DEFAULT now(),
  users_id uuid NOT NULL
);

CREATE TABLE public.pools_table (
  pools_id uuid NOT NULL DEFAULT gen_random_uuid(),
  topics_id uuid NOT NULL,
  pools_created_at text NOT NULL DEFAULT now(),
  challenge_id uuid NOT NULL,
  pools_starting_at text,
  pools_duration bigint,
  pools_status text NOT NULL DEFAULT 'Pools.open'::text,
  pools_job text,
  pools_visible boolean NOT NULL DEFAULT true,
  pools_job_end_at text,
  sort_created_id text NOT NULL DEFAULT tsid(),
  sort_updated_id text NOT NULL DEFAULT tsid(),
  pools_code text NOT NULL DEFAULT generate_pool_code(),
  pools_auth text NOT NULL DEFAULT 'PoolAuth.public'::text,
  pools_allow_submission boolean NOT NULL DEFAULT false,
  pools_graded_at text,
  pools_ranked_at text,
  pools_rewarded_at text,
  pools_completed_at text,
  pools_locale text NOT NULL DEFAULT 'en'::text,
  pools_paid_at text,
  pools_gamified_at text,
  pools_ledger_written_at timestamp with time zone,
  pools_contributors_paid numeric,
  pools_members_paid numeric,
  pools_total_amount numeric,
  pools_dev_charge numeric,
  pools_platform_kept numeric,
  pools_password text,
  pools_members_count integer NOT NULL DEFAULT 0
);

CREATE TABLE public.practice_answer_table (
  practice_round_id uuid NOT NULL,
  "position" integer NOT NULL,
  questions_id uuid NOT NULL,
  served_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
  answered_at timestamp with time zone,
  correct boolean,
  chosen jsonb,
  signals jsonb
);

CREATE TABLE public.practice_round_table (
  practice_round_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  topics_id uuid NOT NULL,
  questions uuid[] NOT NULL,
  locale text NOT NULL DEFAULT 'en'::text,
  started_at timestamp with time zone NOT NULL DEFAULT now(),
  finished_at timestamp with time zone,
  answered integer NOT NULL DEFAULT 0,
  correct integer NOT NULL DEFAULT 0,
  time_ms bigint NOT NULL DEFAULT 0,
  best_run integer NOT NULL DEFAULT 0
);

CREATE TABLE public.prize_hold_table (
  prize_hold_id uuid NOT NULL DEFAULT gen_random_uuid(),
  pools_id uuid NOT NULL,
  users_id uuid NOT NULL,
  amount numeric NOT NULL,
  score integer NOT NULL,
  evidence jsonb NOT NULL,
  hold_status text NOT NULL DEFAULT 'held'::text,
  void_votes uuid[] NOT NULL DEFAULT '{}'::uuid[],
  decided_by uuid,
  decided_note text,
  auto_released boolean NOT NULL DEFAULT false,
  transaction_id uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  decided_at timestamp with time zone
);

CREATE TABLE public.push_device_table (
  push_device_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  kind text NOT NULL,
  address text NOT NULL,
  keys jsonb NOT NULL DEFAULT '{}'::jsonb,
  locale text NOT NULL DEFAULT 'en'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.question_bank_category_table (
  bank_group text NOT NULL,
  topic_category_id uuid NOT NULL
);

CREATE TABLE public.question_bank_draft_table (
  bank_draft_id uuid NOT NULL DEFAULT gen_random_uuid(),
  bank_topic_id uuid NOT NULL,
  bank_draft_subtopic text,
  bank_draft_question text NOT NULL,
  bank_draft_options jsonb NOT NULL,
  bank_draft_explanation text,
  bank_draft_difficulty text,
  bank_draft_judges jsonb,
  bank_draft_passed boolean NOT NULL,
  bank_draft_sample boolean NOT NULL DEFAULT false,
  bank_draft_review text NOT NULL DEFAULT 'waiting'::text,
  bank_draft_source text,
  bank_draft_reviewed_by uuid,
  bank_draft_reviewed_at timestamp with time zone,
  bank_draft_published_question_id uuid,
  bank_draft_created_at timestamp with time zone NOT NULL DEFAULT now(),
  bank_draft_feed text
);

CREATE TABLE public.question_bank_topic_table (
  bank_topic_id uuid NOT NULL DEFAULT gen_random_uuid(),
  bank_topic_name text NOT NULL,
  bank_topic_group text NOT NULL,
  bank_topic_audience text NOT NULL,
  bank_topic_subtopics text[] NOT NULL DEFAULT '{}'::text[],
  bank_topic_target integer NOT NULL DEFAULT 500,
  bank_topic_review text NOT NULL DEFAULT 'sample'::text,
  bank_topic_created_at timestamp with time zone NOT NULL DEFAULT now(),
  bank_topic_published_topic_id uuid
);

CREATE TABLE public.question_correction_pay_table (
  correction_pay_id uuid NOT NULL DEFAULT gen_random_uuid(),
  correction_id uuid NOT NULL,
  pools_id uuid NOT NULL,
  users_id uuid NOT NULL,
  old_rank integer,
  new_rank integer,
  old_price numeric,
  new_price numeric,
  amount numeric NOT NULL,
  pay_status text NOT NULL,
  transaction_id uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.question_correction_table (
  correction_id uuid NOT NULL DEFAULT gen_random_uuid(),
  questions_id uuid NOT NULL,
  decided_by uuid NOT NULL,
  note text,
  creator_id uuid,
  reviewer_id uuid,
  pools_checked integer NOT NULL DEFAULT 0,
  members_paid integer NOT NULL DEFAULT 0,
  total_paid numeric NOT NULL DEFAULT 0,
  credits_given integer NOT NULL DEFAULT 0,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.question_draft_log_table (
  draft_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  topics_id uuid NOT NULL,
  drafts integer NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.question_time_table (
  question_time_id uuid NOT NULL DEFAULT gen_random_uuid(),
  question_time_created_at text NOT NULL DEFAULT now(),
  question_time_value bigint NOT NULL
);

CREATE TABLE public.question_tracker_table (
  question_tracker_id uuid NOT NULL DEFAULT gen_random_uuid(),
  pools_question_id uuid NOT NULL,
  users_id uuid NOT NULL,
  question_tracker_time_taken numeric NOT NULL,
  question_tracker_question_status text NOT NULL DEFAULT 'Question.submitted'::text,
  question_tracker_created_at text NOT NULL DEFAULT now(),
  question_tracker_updated_at text NOT NULL DEFAULT now(),
  sort_updated_id text DEFAULT tsid(),
  sort_created_id text DEFAULT tsid(),
  question_tracker_signals jsonb
);

CREATE TABLE public.question_type_table (
  question_type_id uuid NOT NULL DEFAULT gen_random_uuid(),
  question_type_created_at text NOT NULL DEFAULT now(),
  question_type_available boolean NOT NULL DEFAULT true,
  question_type_local_identity text NOT NULL,
  question_type_identity jsonb NOT NULL
);

CREATE TABLE public.questions_table (
  questions_id uuid NOT NULL DEFAULT gen_random_uuid(),
  topics_id uuid NOT NULL,
  questions_created_at text NOT NULL DEFAULT now(),
  questions_updated_at text NOT NULL DEFAULT now(),
  question_time_id uuid NOT NULL,
  question_type_id uuid NOT NULL,
  questions_visible boolean NOT NULL DEFAULT true,
  topic_category_id uuid NOT NULL,
  sort_updated_id text NOT NULL DEFAULT tsid(),
  sort_created_id text NOT NULL DEFAULT tsid(),
  questions_identity jsonb NOT NULL,
  questions_image text,
  questions_created_by jsonb NOT NULL DEFAULT '{}'::jsonb,
  questions_reviewed_by jsonb NOT NULL DEFAULT '{}'::jsonb,
  country_control jsonb NOT NULL,
  language_control jsonb NOT NULL,
  age_control jsonb NOT NULL,
  gender_control jsonb NOT NULL,
  approval_status jsonb NOT NULL DEFAULT '{}'::jsonb,
  visibility text NOT NULL DEFAULT 'public'::text,
  questions_bank text NOT NULL DEFAULT 'paid'::text,
  questions_explanation jsonb NOT NULL DEFAULT '{}'::jsonb,
  questions_source text,
  questions_suspended_at timestamp with time zone,
  questions_pulled_at timestamp with time zone
);

CREATE TABLE public.redeem_code_rule_table (
  redeem_code_rule_id uuid NOT NULL DEFAULT gen_random_uuid(),
  redeem_code_rule_top boolean NOT NULL DEFAULT false,
  redeem_code_rule_mid boolean NOT NULL DEFAULT false,
  redeem_code_rule_bot boolean NOT NULL DEFAULT false,
  redeem_code_rule_rank1 boolean NOT NULL DEFAULT false,
  redeem_code_rule_rank2 boolean NOT NULL DEFAULT false,
  redeem_code_rule_rank3 boolean NOT NULL DEFAULT false,
  redeem_code_rule_created_at text NOT NULL DEFAULT now()
);

CREATE TABLE public.redeem_code_table (
  redeem_code_id uuid NOT NULL DEFAULT gen_random_uuid(),
  redeem_code_value text NOT NULL,
  redeem_code_amount bigint NOT NULL,
  redeem_code_expires timestamp with time zone,
  redeem_code_active boolean NOT NULL DEFAULT true,
  users_id uuid NOT NULL,
  redeem_code_created_at text NOT NULL DEFAULT now(),
  redeem_code_visible boolean NOT NULL DEFAULT true,
  redeem_code_rule_id uuid,
  sort_created_id text NOT NULL DEFAULT tsid(),
  giveback_id uuid,
  redeem_code_description text NOT NULL DEFAULT 'REDEEM CODE'::text,
  redeem_code_source text,
  redeem_code_backing text,
  redeem_code_closed_at timestamp with time zone,
  redeem_code_kept interval
);

CREATE TABLE public.redeemable_table (
  redeemable_id uuid NOT NULL DEFAULT gen_random_uuid(),
  redeem_code_id uuid NOT NULL,
  users_id uuid NOT NULL,
  redeemable_status text NOT NULL,
  redeemable_created_at text NOT NULL DEFAULT now()
);

CREATE TABLE public.redirect_consume_table (
  redirect_consume_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid,
  redirect_link_id text NOT NULL,
  redirect_consume_used boolean DEFAULT false,
  redirect_consume_created_at text NOT NULL DEFAULT now(),
  redirect_consume_expires_at text,
  redirect_consume_query text
);

CREATE TABLE public.redirect_link_table (
  redirect_link_id text NOT NULL,
  redirect_link_value text NOT NULL,
  created_at text NOT NULL DEFAULT now()
);

CREATE TABLE public.reel_post_table (
  post_id uuid NOT NULL DEFAULT gen_random_uuid(),
  reel text,
  question uuid,
  place text NOT NULL,
  state text NOT NULL,
  by_hand boolean NOT NULL DEFAULT false,
  container text,
  tries integer NOT NULL DEFAULT 0,
  url text,
  why text,
  asked_by uuid,
  asked_at timestamp with time zone NOT NULL DEFAULT now(),
  sent_at timestamp with time zone,
  done_at timestamp with time zone
);

CREATE TABLE public.reel_setting_table (
  one boolean NOT NULL DEFAULT true,
  daily boolean NOT NULL DEFAULT false,
  questions boolean NOT NULL DEFAULT false,
  instagram_id text,
  instagram_name text,
  key_until timestamp with time zone,
  note text,
  changed_by uuid,
  changed_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.reel_table (
  reel text NOT NULL,
  title text NOT NULL,
  kind text NOT NULL,
  caption text NOT NULL DEFAULT ''::text,
  goes text,
  video text NOT NULL,
  cover text,
  seconds numeric(6,1),
  bytes bigint,
  made_by uuid,
  made_at timestamp with time zone NOT NULL DEFAULT now(),
  gone_at timestamp with time zone
);

CREATE TABLE public.reminder_table (
  users_id uuid NOT NULL,
  tonight boolean NOT NULL DEFAULT false,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.reports_table (
  reports_id uuid NOT NULL DEFAULT gen_random_uuid(),
  reports_type text NOT NULL,
  reports_activity text NOT NULL,
  reports_by uuid NOT NULL,
  reports_user_involved uuid NOT NULL,
  reports_created_at text NOT NULL DEFAULT now()
);

CREATE TABLE public.reward_table (
  reward_id uuid NOT NULL DEFAULT gen_random_uuid(),
  reward_created_at text NOT NULL DEFAULT now(),
  reward_value numeric NOT NULL,
  reward_limit bigint,
  reward_type text NOT NULL,
  reward_expires_hour bigint,
  reward_instruction jsonb NOT NULL
);

CREATE TABLE public.role_grants (
  role_grants_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  roles_id_from uuid,
  roles_id_to uuid NOT NULL,
  role_grants_reason text NOT NULL,
  role_grants_evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  role_grants_by uuid,
  role_grants_note text,
  role_grants_created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.role_requests (
  role_requests_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  roles_id uuid NOT NULL,
  role_requests_status text NOT NULL DEFAULT 'RoleRequest.pending'::text,
  role_requests_note text,
  role_requests_evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  role_requests_decided_by uuid,
  role_requests_decision_note text,
  role_requests_created_at timestamp with time zone NOT NULL DEFAULT now(),
  role_requests_decided_at timestamp with time zone
);

CREATE TABLE public.role_requirements (
  roles_id uuid NOT NULL,
  role_requirements_route text NOT NULL,
  role_requirements_rules jsonb NOT NULL DEFAULT '[]'::jsonb,
  role_requirements_updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.roles_table (
  roles_id uuid NOT NULL DEFAULT gen_random_uuid(),
  roles_created_at text NOT NULL DEFAULT now(),
  roles_is_public boolean NOT NULL DEFAULT false,
  roles_checker text NOT NULL,
  roles_identity jsonb NOT NULL,
  roles_level integer NOT NULL,
  roles_is_personal_entry boolean NOT NULL DEFAULT true,
  roles_access jsonb NOT NULL DEFAULT '{}'::jsonb,
  roles_buy_in numeric,
  roles_perks jsonb NOT NULL DEFAULT '{}'::jsonb,
  roles_streak_amount numeric NOT NULL DEFAULT 0,
  roles_streak_duration integer NOT NULL DEFAULT 30,
  roles_streak_expires integer NOT NULL DEFAULT 24
);

CREATE TABLE public.scheduled_game_pool_table (
  game_date date NOT NULL,
  pools_id uuid NOT NULL
);

CREATE TABLE public.scheduled_game_table (
  game_date date NOT NULL,
  pools_id uuid,
  topics_id uuid NOT NULL,
  challenge_id uuid NOT NULL,
  starts_at timestamp with time zone NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  reminded_at timestamp with time zone
);

CREATE TABLE public.seat_device_table (
  pools_id uuid NOT NULL,
  users_id uuid NOT NULL,
  session_id uuid,
  ip text,
  user_agent text,
  device_name text,
  platform text,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.security_audit_log (
  audit_id bigint NOT NULL,
  occurred_at timestamp with time zone NOT NULL DEFAULT now(),
  event_type text NOT NULL,
  users_id uuid,
  session_id uuid,
  source text NOT NULL DEFAULT 'system'::text,
  ip text,
  user_agent text,
  detail jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE public.session_devices (
  session_id uuid NOT NULL,
  user_id uuid NOT NULL,
  device_name text,
  platform text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  alerted_at timestamp with time zone
);

CREATE TABLE public.session_locks (
  session_id uuid NOT NULL,
  user_id uuid NOT NULL,
  unlocked_until timestamp with time zone NOT NULL,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.share_answer_table (
  share_attempt_id uuid NOT NULL,
  share_question_id uuid NOT NULL,
  share_option_id uuid,
  share_answer_right boolean NOT NULL,
  share_answer_ms integer NOT NULL,
  share_answer_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.share_attempt_table (
  share_attempt_id uuid NOT NULL DEFAULT gen_random_uuid(),
  share_quiz_id uuid NOT NULL,
  share_attempt_player uuid NOT NULL,
  share_attempt_name text NOT NULL,
  share_attempt_guest boolean NOT NULL,
  share_attempt_order uuid[] NOT NULL,
  share_attempt_index smallint NOT NULL DEFAULT 0,
  share_attempt_served timestamp with time zone,
  share_attempt_correct smallint NOT NULL DEFAULT 0,
  share_attempt_ms integer NOT NULL DEFAULT 0,
  share_attempt_started timestamp with time zone NOT NULL DEFAULT now(),
  share_attempt_done timestamp with time zone
);

CREATE TABLE public.share_claim_table (
  share_claim_token text NOT NULL,
  share_claim_guest uuid NOT NULL,
  share_claim_created timestamp with time zone NOT NULL DEFAULT now(),
  share_claim_used timestamp with time zone,
  share_claim_by uuid
);

CREATE TABLE public.share_comment_report_table (
  share_comment_id uuid NOT NULL,
  share_report_by uuid NOT NULL,
  share_report_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.share_comment_table (
  share_comment_id uuid NOT NULL DEFAULT gen_random_uuid(),
  share_quiz_id uuid NOT NULL,
  share_comment_author uuid NOT NULL,
  share_comment_body text NOT NULL,
  share_comment_created timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
  share_comment_hidden timestamp with time zone,
  share_comment_hidden_by text,
  share_comment_parent uuid,
  share_comment_reply_to uuid
);

CREATE TABLE public.share_group_member_table (
  share_group_id uuid NOT NULL,
  users_id uuid NOT NULL,
  joined_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.share_group_table (
  share_group_id uuid NOT NULL DEFAULT gen_random_uuid(),
  share_group_owner uuid NOT NULL,
  share_group_name text NOT NULL,
  share_group_code text NOT NULL,
  share_group_created_at timestamp with time zone NOT NULL DEFAULT now(),
  share_group_closed_at timestamp with time zone
);

CREATE TABLE public.share_option_table (
  share_option_id uuid NOT NULL DEFAULT gen_random_uuid(),
  share_question_id uuid NOT NULL,
  share_option_position smallint NOT NULL,
  share_option_body text NOT NULL,
  share_option_is_correct boolean NOT NULL DEFAULT false
);

CREATE TABLE public.share_question_table (
  share_question_id uuid NOT NULL DEFAULT gen_random_uuid(),
  share_quiz_id uuid NOT NULL,
  share_question_position smallint NOT NULL,
  share_question_body text NOT NULL,
  share_question_note text,
  feed_answers integer NOT NULL DEFAULT 0,
  feed_rights integer NOT NULL DEFAULT 0
);

CREATE TABLE public.share_quiz_table (
  share_quiz_id uuid NOT NULL DEFAULT gen_random_uuid(),
  share_quiz_code text NOT NULL,
  share_quiz_owner uuid NOT NULL,
  share_quiz_title text NOT NULL,
  share_quiz_cover text,
  share_quiz_seconds smallint NOT NULL DEFAULT 20,
  share_quiz_status text NOT NULL DEFAULT 'open'::text,
  share_quiz_plays integer NOT NULL DEFAULT 0,
  share_quiz_created_at timestamp with time zone NOT NULL DEFAULT now(),
  share_quiz_closed_at timestamp with time zone,
  share_group_id uuid
);

CREATE TABLE public.share_reward_table (
  share_quiz_id uuid NOT NULL,
  host_id uuid NOT NULL,
  kind text NOT NULL,
  amount_each numeric NOT NULL,
  winners integer NOT NULL,
  pass_pct integer NOT NULL,
  fee numeric NOT NULL DEFAULT 0,
  fund_tx uuid,
  fee_tx uuid,
  refund_tx uuid,
  refunded numeric NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'funded'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  closed_at timestamp with time zone
);

CREATE TABLE public.share_reward_winner_table (
  share_quiz_id uuid NOT NULL,
  users_id uuid NOT NULL,
  share_attempt_id uuid NOT NULL,
  place integer NOT NULL,
  paid_as text,
  status text NOT NULL,
  tx uuid,
  code uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  paid_at timestamp with time zone
);

CREATE TABLE public.sign_in_try_table (
  who text NOT NULL,
  place text NOT NULL,
  at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.sign_up_ticket_table (
  ticket uuid NOT NULL DEFAULT gen_random_uuid(),
  place text NOT NULL,
  made_at timestamp with time zone NOT NULL DEFAULT now(),
  used_at timestamp with time zone
);

CREATE TABLE public.staff_change_table (
  staff_change_id bigint NOT NULL,
  users_id uuid NOT NULL,
  jobs text[] NOT NULL,
  changed_by uuid NOT NULL,
  changed_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.staff_pass_table (
  users_id uuid NOT NULL,
  password_at timestamp with time zone NOT NULL
);

CREATE TABLE public.staff_table (
  users_id uuid NOT NULL,
  jobs text[] NOT NULL,
  active boolean NOT NULL DEFAULT true,
  since timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.statement_turn_table (
  users_id uuid NOT NULL,
  asked_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.story_end_table (
  story text NOT NULL,
  ending text NOT NULL,
  bucket smallint NOT NULL,
  n bigint NOT NULL DEFAULT 0
);

CREATE TABLE public.subject_table (
  subject text NOT NULL,
  topics_id uuid,
  feed_topic text NOT NULL,
  names text NOT NULL,
  words text NOT NULL
);

CREATE TABLE public.suspicious_activities (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  activity_type text NOT NULL,
  description text NOT NULL,
  severity text NOT NULL,
  status text NOT NULL DEFAULT 'pending'::text,
  reviewed_by uuid,
  reviewed_at timestamp with time zone,
  metadata jsonb,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.tell_us_line_table (
  line_id bigint NOT NULL,
  tell_id uuid NOT NULL,
  team boolean NOT NULL,
  note boolean NOT NULL DEFAULT false,
  written_by uuid,
  body text NOT NULL DEFAULT ''::text,
  picture text,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.tell_us_table (
  tell_id uuid NOT NULL DEFAULT gen_random_uuid(),
  tell_no bigint NOT NULL,
  users_id uuid,
  reply_email text,
  kind text NOT NULL,
  place text NOT NULL DEFAULT ''::text,
  about uuid,
  device text NOT NULL DEFAULT ''::text,
  locale text NOT NULL DEFAULT 'en'::text,
  mark text,
  state text NOT NULL DEFAULT 'open'::text,
  taken_by uuid,
  taken_at timestamp with time zone,
  seen_at timestamp with time zone NOT NULL DEFAULT now(),
  stars smallint,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  waits_at timestamp with time zone NOT NULL DEFAULT now(),
  last_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.topic_category_table (
  topic_category_id uuid NOT NULL DEFAULT gen_random_uuid(),
  topic_category_visible boolean NOT NULL DEFAULT true,
  topic_category_created_at text NOT NULL DEFAULT now(),
  topic_category_updated_at text NOT NULL DEFAULT now(),
  sort_updated_id text NOT NULL DEFAULT tsid(),
  sort_created_id text NOT NULL DEFAULT tsid(),
  topic_category_identity jsonb NOT NULL,
  topic_category_image text,
  topic_category_created_by jsonb NOT NULL DEFAULT '{}'::jsonb,
  topic_category_reviewed_by jsonb NOT NULL DEFAULT '{}'::jsonb,
  country_control jsonb NOT NULL,
  language_control jsonb NOT NULL,
  age_control jsonb NOT NULL,
  gender_control jsonb NOT NULL,
  approval_status jsonb NOT NULL DEFAULT '{}'::jsonb,
  visibility text NOT NULL DEFAULT 'public'::text
);

CREATE TABLE public.topic_count_table (
  topics_id uuid NOT NULL,
  n integer NOT NULL,
  good integer NOT NULL,
  practice integer NOT NULL,
  games integer NOT NULL DEFAULT 0
);

CREATE TABLE public.topic_settings_table (
  topic_settings_id uuid NOT NULL DEFAULT gen_random_uuid(),
  topic_category_id uuid,
  users_id uuid NOT NULL,
  topic_settings_created_at text NOT NULL DEFAULT now(),
  topic_settings_updated_at text NOT NULL DEFAULT now(),
  topic_is_favourite boolean NOT NULL DEFAULT false,
  topic_is_recent boolean NOT NULL DEFAULT false,
  topics_id uuid,
  sort_updated_id text NOT NULL DEFAULT tsid(),
  sort_created_id text NOT NULL DEFAULT tsid()
);

CREATE TABLE public.topics_metrics_table (
  topics_metrics_id uuid NOT NULL DEFAULT gen_random_uuid(),
  topics_id uuid NOT NULL,
  topics_metrics_is_liked boolean,
  topics_metrics_is_commented boolean,
  topics_metrics_rating numeric,
  users_id uuid NOT NULL,
  topics_metrics_created_at text NOT NULL DEFAULT now()
);

CREATE TABLE public.topics_table (
  topics_id uuid NOT NULL DEFAULT gen_random_uuid(),
  topics_created_at text NOT NULL DEFAULT now(),
  topics_visible boolean NOT NULL DEFAULT true,
  topic_category_id uuid NOT NULL,
  topics_updated_at text NOT NULL DEFAULT now(),
  sort_updated_id text NOT NULL DEFAULT tsid(),
  sort_created_id text NOT NULL DEFAULT tsid(),
  topics_identity jsonb NOT NULL,
  topics_image text,
  topics_created_by jsonb NOT NULL DEFAULT '{}'::jsonb,
  topics_reviewed_by jsonb NOT NULL DEFAULT '{}'::jsonb,
  country_control jsonb NOT NULL,
  language_control jsonb NOT NULL,
  age_control jsonb NOT NULL,
  gender_control jsonb NOT NULL,
  approval_status jsonb NOT NULL DEFAULT '{}'::jsonb,
  visibility text NOT NULL DEFAULT 'public'::text
);

CREATE TABLE public.transaction_table (
  transaction_id uuid NOT NULL DEFAULT gen_random_uuid(),
  transaction_sender_amount numeric NOT NULL,
  transaction_sender_rate numeric NOT NULL,
  transaction_created_at text NOT NULL DEFAULT now(),
  transaction_sender_status text NOT NULL DEFAULT 'TransactionStatus.pending'::text,
  payment_profile_sender_id uuid NOT NULL,
  payment_profile_receiver_id uuid NOT NULL,
  transaction_type text NOT NULL,
  transaction_receiver_amount numeric NOT NULL,
  transaction_sender_reference text NOT NULL DEFAULT generate_transaction_internal_ref(),
  transaction_receiver_reference text NOT NULL DEFAULT generate_transaction_external_ref(),
  sort_created_id text NOT NULL DEFAULT tsid(),
  transaction_fee numeric NOT NULL,
  transaction_receiver_rate numeric NOT NULL,
  pools_id uuid,
  transaction_receiver_status text NOT NULL DEFAULT 'TransactionStatus.pending'::text,
  users_balance_old_amount numeric NOT NULL,
  users_balance_new_amount numeric NOT NULL,
  transaction_external_id text,
  transaction_service text,
  transaction_ledger_status text,
  transaction_ledger_retries smallint NOT NULL DEFAULT 0,
  transaction_updated_at timestamp with time zone NOT NULL DEFAULT now(),
  transaction_external_fee numeric,
  transaction_balance_written boolean NOT NULL DEFAULT false,
  transaction_retry_status boolean NOT NULL DEFAULT false,
  transaction_security_hash_key text,
  transaction_idempotency_key text
);

CREATE TABLE public.user_engagement_progress_table (
  users_id uuid NOT NULL DEFAULT gen_random_uuid(),
  pools_id uuid NOT NULL,
  user_engagement_progress_points numeric NOT NULL DEFAULT 0.0,
  user_engagement_progress_questions bigint NOT NULL DEFAULT '0'::bigint,
  user_engagement_progress_quiz_count bigint NOT NULL DEFAULT '0'::bigint,
  user_engagement_progress_created_at text NOT NULL DEFAULT now(),
  user_engagement_progress_time numeric NOT NULL DEFAULT 0.0,
  user_engagement_progress_win_count bigint NOT NULL DEFAULT '0'::bigint,
  user_engagement_total_questions bigint NOT NULL DEFAULT '0'::bigint,
  user_engagement_total_time bigint NOT NULL DEFAULT '0'::bigint
);

CREATE TABLE public.users_followers_table (
  users_followers_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_creator_id uuid,
  users_id uuid NOT NULL,
  users_followers_created_at text NOT NULL DEFAULT now()
);

CREATE TABLE public.users_settings_table (
  users_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_settings_created_at text NOT NULL DEFAULT now()
);

CREATE TABLE public.users_table (
  users_id uuid NOT NULL,
  users_username text NOT NULL,
  users_names text NOT NULL,
  users_email text NOT NULL,
  users_dob text NOT NULL,
  users_sex text NOT NULL,
  users_profile_index text,
  roles_id uuid NOT NULL,
  users_active boolean NOT NULL DEFAULT false,
  users_verified boolean NOT NULL DEFAULT false,
  country_id uuid NOT NULL,
  language_id uuid NOT NULL,
  users_created_at text NOT NULL DEFAULT now(),
  users_updated_at text NOT NULL DEFAULT now(),
  users_phone text NOT NULL,
  users_login_type text NOT NULL,
  users_referred_id uuid,
  users_referred_status text NOT NULL DEFAULT 'Referral.none'::text,
  sort_created_id text NOT NULL DEFAULT tsid(),
  users_image text,
  users_roles_access jsonb NOT NULL DEFAULT '{}'::jsonb,
  transaction_id uuid,
  users_activation_at timestamp with time zone,
  translation_language_id uuid,
  translation_language_verified boolean NOT NULL DEFAULT false
);

CREATE TABLE public.verified_table (
  users_id uuid NOT NULL,
  kind text NOT NULL,
  link text NOT NULL,
  number text,
  verified_at timestamp with time zone NOT NULL DEFAULT now(),
  verified_by uuid,
  ended_at timestamp with time zone,
  ended_why text
);

CREATE TABLE public.verify_request_table (
  verify_request_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  kind text NOT NULL,
  link text NOT NULL,
  number text,
  status text NOT NULL DEFAULT 'waiting'::text,
  reason text,
  created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
  decided_at timestamp with time zone,
  decided_by uuid
);

CREATE TABLE public.wallet_balance_table (
  payment_wallet_id uuid NOT NULL,
  currency text NOT NULL,
  user_principal numeric NOT NULL DEFAULT 0,
  our_profit numeric NOT NULL DEFAULT 0,
  wallet_balance numeric NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  wallet_float_minimum numeric NOT NULL DEFAULT 0,
  wallet_float_target numeric NOT NULL DEFAULT 0,
  replenish_needed boolean NOT NULL DEFAULT false,
  last_alert_at timestamp with time zone,
  wallet_settlement_rate numeric NOT NULL DEFAULT 0.70
);

CREATE TABLE public.wallet_ledger_table (
  wallet_ledger_id uuid NOT NULL DEFAULT gen_random_uuid(),
  payment_wallet_id uuid NOT NULL,
  transaction_id uuid,
  transaction_type text NOT NULL,
  gross_amount numeric NOT NULL,
  principal_amount numeric NOT NULL,
  flutterwave_fee_amount numeric NOT NULL,
  our_profit_amount numeric NOT NULL,
  adc_amount numeric NOT NULL,
  exchange_rate numeric NOT NULL,
  method_checker text,
  currency text NOT NULL,
  wallet_ledger_created_at text NOT NULL DEFAULT now(),
  sort_created_id text NOT NULL DEFAULT tsid(),
  pools_id uuid,
  reconciled_at timestamp with time zone,
  redeem_code_id uuid
);

-- ============================================================
-- CONSTRAINTS (PK, UNIQUE, CHECK, FK)
-- ============================================================

ALTER TABLE public.question_correction_table ADD CONSTRAINT question_correction_table_pkey PRIMARY KEY (correction_id);

ALTER TABLE public.share_attempt_table ADD CONSTRAINT share_attempt_table_pkey PRIMARY KEY (share_attempt_id);

ALTER TABLE public.question_tracker_table ADD CONSTRAINT question_tracker_table_pkey PRIMARY KEY (question_tracker_id);

ALTER TABLE public.question_correction_pay_table ADD CONSTRAINT question_correction_pay_table_pkey PRIMARY KEY (correction_pay_id);

ALTER TABLE public.question_type_table ADD CONSTRAINT question_type_table_pkey PRIMARY KEY (question_type_id);

ALTER TABLE public.share_claim_table ADD CONSTRAINT share_claim_table_pkey PRIMARY KEY (share_claim_token);

ALTER TABLE public.questions_table ADD CONSTRAINT questions_table_pkey PRIMARY KEY (questions_id);

ALTER TABLE public.share_quiz_table ADD CONSTRAINT share_quiz_table_pkey PRIMARY KEY (share_quiz_id);

ALTER TABLE public.share_option_table ADD CONSTRAINT share_option_table_pkey PRIMARY KEY (share_option_id);

ALTER TABLE public.reports_table ADD CONSTRAINT reports_t_pkey PRIMARY KEY (reports_id);

ALTER TABLE public.share_question_table ADD CONSTRAINT share_question_table_pkey PRIMARY KEY (share_question_id);

ALTER TABLE public.scheduled_game_table ADD CONSTRAINT scheduled_game_table_pkey PRIMARY KEY (game_date);

ALTER TABLE public.guardian_consent_table ADD CONSTRAINT guardian_consent_table_pkey PRIMARY KEY (consent_id);

ALTER TABLE public.personalized_table ADD CONSTRAINT personalized_table_pkey PRIMARY KEY (personalized_id);

ALTER TABLE public.pools_members_table ADD CONSTRAINT pools_members_table_pkey PRIMARY KEY (pools_members_id);

ALTER TABLE public.geo_blocklist ADD CONSTRAINT geo_blocklist_pkey PRIMARY KEY (id);

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_campaign_table_pkey PRIMARY KEY (campaign_id);

ALTER TABLE public.notification_table ADD CONSTRAINT notification_table_pkey PRIMARY KEY (notification_id);

ALTER TABLE public.pools_table ADD CONSTRAINT pools_table_pkey PRIMARY KEY (pools_id);

ALTER TABLE public.play_grant_table ADD CONSTRAINT play_grant_table_pkey PRIMARY KEY (session_id);

ALTER TABLE public.question_time_table ADD CONSTRAINT question_time_table_pkey PRIMARY KEY (question_time_id);

ALTER TABLE public.answer_report_table ADD CONSTRAINT answer_report_table_pkey PRIMARY KEY (answer_report_id);

ALTER TABLE public.fraud_logs ADD CONSTRAINT fraud_logs_pkey PRIMARY KEY (id);

ALTER TABLE public.flutterwave_customer_table ADD CONSTRAINT flutterwave_customer_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.share_group_member_table ADD CONSTRAINT share_group_member_table_pkey PRIMARY KEY (share_group_id, users_id);

ALTER TABLE public.pairing_flag_table ADD CONSTRAINT pairing_flag_table_pkey PRIMARY KEY (user_a, user_b, window_end);

ALTER TABLE public.suspicious_activities ADD CONSTRAINT suspicious_activities_pkey PRIMARY KEY (id);

ALTER TABLE public.share_group_table ADD CONSTRAINT share_group_table_pkey PRIMARY KEY (share_group_id);

ALTER TABLE public.invite_bonus_table ADD CONSTRAINT invite_bonus_table_pkey PRIMARY KEY (friend, kind, beneficiary);

ALTER TABLE public.newsletter_table ADD CONSTRAINT newsletter_table_pkey PRIMARY KEY (newsletter_id);

ALTER TABLE public.achievements_table ADD CONSTRAINT achievements_table_pkey PRIMARY KEY (achievements_id);

ALTER TABLE public.balance_clear_table ADD CONSTRAINT balance_clear_table_pkey PRIMARY KEY (balance_clear_id);

ALTER TABLE public.ip_geo_cache ADD CONSTRAINT ip_geo_cache_pkey PRIMARY KEY (ip);

ALTER TABLE public._unused_category_group_table ADD CONSTRAINT category_group_table_pkey PRIMARY KEY (category_group_id);

ALTER TABLE public.backup_run_table ADD CONSTRAINT backup_run_table_pkey PRIMARY KEY (at);

ALTER TABLE public.count_roll_table ADD CONSTRAINT count_roll_table_pkey PRIMARY KEY (one);

ALTER TABLE public.credit_pot_table ADD CONSTRAINT credit_pot_table_pkey PRIMARY KEY (pot);

ALTER TABLE public.income_envelope_table ADD CONSTRAINT income_envelope_table_pkey PRIMARY KEY (envelope);

ALTER TABLE public._earned_roles_migration ADD CONSTRAINT _earned_roles_migration_pkey PRIMARY KEY (key);

ALTER TABLE public.challenge_table ADD CONSTRAINT challenge_table_pkey PRIMARY KEY (challenge_id);

ALTER TABLE public.country_table ADD CONSTRAINT country_table_pkey PRIMARY KEY (country_id);

ALTER TABLE public.role_requirements ADD CONSTRAINT role_requirements_pkey PRIMARY KEY (roles_id);

ALTER TABLE public.invite_earning_table ADD CONSTRAINT invite_earning_table_pkey PRIMARY KEY (invite_earning_id);

ALTER TABLE public.content_translator_table ADD CONSTRAINT content_translator_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.security_audit_log ADD CONSTRAINT security_audit_log_pkey PRIMARY KEY (audit_id);

ALTER TABLE public.feed_topic_table ADD CONSTRAINT feed_topic_table_pkey PRIMARY KEY (feed_topic);

ALTER TABLE public.sign_up_ticket_table ADD CONSTRAINT sign_up_ticket_table_pkey PRIMARY KEY (ticket);

ALTER TABLE public.features_table ADD CONSTRAINT features_table_pkey PRIMARY KEY (features_id);

ALTER TABLE public.giveback_table ADD CONSTRAINT giveback_table_pkey PRIMARY KEY (giveback_id);

ALTER TABLE public.question_draft_log_table ADD CONSTRAINT question_draft_log_table_pkey PRIMARY KEY (draft_id);

ALTER TABLE public.language_table ADD CONSTRAINT language_table_pkey PRIMARY KEY (language_id);

ALTER TABLE public.money_watch_run_table ADD CONSTRAINT money_watch_run_table_pkey PRIMARY KEY (one);

ALTER TABLE public.role_grants ADD CONSTRAINT role_grants_pkey PRIMARY KEY (role_grants_id);

ALTER TABLE public.play_credit_hold_table ADD CONSTRAINT play_credit_hold_table_pkey PRIMARY KEY (hold_id);

ALTER TABLE public.mission_table ADD CONSTRAINT mission_table_pkey PRIMARY KEY (mission_id);

ALTER TABLE public.money_watch_table ADD CONSTRAINT money_watch_table_pkey PRIMARY KEY (kind, ref);

ALTER TABLE public.play_credit_setting_table ADD CONSTRAINT play_credit_setting_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.option_tracker_table ADD CONSTRAINT option_tracker_table_pkey PRIMARY KEY (option_tracker_id);

ALTER TABLE public.role_requests ADD CONSTRAINT role_requests_pkey PRIMARY KEY (role_requests_id);

ALTER TABLE public.friend_table ADD CONSTRAINT friend_table_pkey PRIMARY KEY (friend_low, friend_high);

ALTER TABLE public.session_locks ADD CONSTRAINT session_locks_pkey PRIMARY KEY (session_id);

ALTER TABLE public.share_answer_table ADD CONSTRAINT share_answer_table_pkey PRIMARY KEY (share_attempt_id, share_question_id);

ALTER TABLE public.hunt_find_table ADD CONSTRAINT hunt_find_table_pkey PRIMARY KEY (hunt_code_id, users_id);

ALTER TABLE public.share_comment_report_table ADD CONSTRAINT share_comment_report_table_pkey PRIMARY KEY (share_comment_id, share_report_by);

ALTER TABLE public.share_comment_table ADD CONSTRAINT share_comment_table_pkey PRIMARY KEY (share_comment_id);

ALTER TABLE public.subject_table ADD CONSTRAINT subject_table_pkey PRIMARY KEY (subject);

ALTER TABLE public.hunt_code_table ADD CONSTRAINT hunt_code_table_pkey PRIMARY KEY (hunt_code_id);

ALTER TABLE public.options_table ADD CONSTRAINT options_table_pkey PRIMARY KEY (options_id);

ALTER TABLE public.feed_subject_taste_table ADD CONSTRAINT feed_subject_taste_table_pkey PRIMARY KEY (users_id, subject);

ALTER TABLE public.hunt_table ADD CONSTRAINT hunt_table_pkey PRIMARY KEY (hunt_id);

ALTER TABLE public.advert_view_table ADD CONSTRAINT advert_view_table_pkey PRIMARY KEY (view_id);

ALTER TABLE public.scheduled_game_pool_table ADD CONSTRAINT scheduled_game_pool_table_pkey PRIMARY KEY (game_date, pools_id);

ALTER TABLE public.reward_table ADD CONSTRAINT reward_table_pkey PRIMARY KEY (reward_id);

ALTER TABLE public.question_bank_category_table ADD CONSTRAINT question_bank_category_table_pkey PRIMARY KEY (bank_group);

ALTER TABLE public.pools_question_serve_table ADD CONSTRAINT pools_question_serve_table_pkey PRIMARY KEY (pools_question_id, users_id);

ALTER TABLE public.roles_table ADD CONSTRAINT roles_table_pkey PRIMARY KEY (roles_id);

ALTER TABLE public.reel_setting_table ADD CONSTRAINT reel_setting_table_pkey PRIMARY KEY (one);

ALTER TABLE public.topic_category_table ADD CONSTRAINT topic_category_table_pkey PRIMARY KEY (topic_category_id);

ALTER TABLE public.topic_settings_table ADD CONSTRAINT topic_settings_table_pkey PRIMARY KEY (topic_settings_id);

ALTER TABLE public.topics_metrics_table ADD CONSTRAINT topics_metrics_table_pkey PRIMARY KEY (topics_metrics_id);

ALTER TABLE public.reel_post_table ADD CONSTRAINT reel_post_table_pkey PRIMARY KEY (post_id);

ALTER TABLE public.reel_table ADD CONSTRAINT reel_table_pkey PRIMARY KEY (reel);

ALTER TABLE public.topics_table ADD CONSTRAINT topics_table_pkey PRIMARY KEY (topics_id);

ALTER TABLE public.transaction_table ADD CONSTRAINT transaction_table_pkey PRIMARY KEY (transaction_id);

ALTER TABLE public.users_followers_table ADD CONSTRAINT users_followers_table_pkey PRIMARY KEY (users_followers_id);

ALTER TABLE public.users_settings_table ADD CONSTRAINT users_settings_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.users_table ADD CONSTRAINT users_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.engagement_levels_table ADD CONSTRAINT engagement_levels_table_pkey PRIMARY KEY (engagement_levels_id);

ALTER TABLE public.media_operation_table ADD CONSTRAINT media_operation_table_pkey PRIMARY KEY (media_operation_id);

ALTER TABLE public.story_end_table ADD CONSTRAINT story_end_table_pkey PRIMARY KEY (story, ending, bucket);

ALTER TABLE public.grow_told_table ADD CONSTRAINT grow_told_table_pkey PRIMARY KEY (run_id, users_id);

ALTER TABLE public.grow_run_table ADD CONSTRAINT grow_run_table_pkey PRIMARY KEY (run_id);

ALTER TABLE public.redirect_link_table ADD CONSTRAINT redirect_link_table_pkey PRIMARY KEY (redirect_link_id);

ALTER TABLE public.session_devices ADD CONSTRAINT session_devices_pkey PRIMARY KEY (session_id);

ALTER TABLE public.daily_streaks_table ADD CONSTRAINT daily_streaks_table_2_pkey PRIMARY KEY (daily_streaks_id);

ALTER TABLE public.grow_play_table ADD CONSTRAINT grow_play_table_pkey PRIMARY KEY (play);

ALTER TABLE public.grow_from_table ADD CONSTRAINT grow_from_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.wallet_ledger_table ADD CONSTRAINT wallet_ledger_table_pkey PRIMARY KEY (wallet_ledger_id);

ALTER TABLE public.grow_open_table ADD CONSTRAINT grow_open_table_pkey PRIMARY KEY (slug, day);

ALTER TABLE public.grow_link_table ADD CONSTRAINT grow_link_table_pkey PRIMARY KEY (slug);

ALTER TABLE public.staff_pass_table ADD CONSTRAINT staff_pass_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.maker_count_table ADD CONSTRAINT maker_count_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.staff_change_table ADD CONSTRAINT staff_change_table_pkey PRIMARY KEY (staff_change_id);

ALTER TABLE public.staff_table ADD CONSTRAINT staff_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.goal_done_table ADD CONSTRAINT goal_done_table_pkey PRIMARY KEY (users_id, period, goal_key, tier);

ALTER TABLE public.gender_table ADD CONSTRAINT gender_table_pkey PRIMARY KEY (gender_id);

ALTER TABLE public.goal_table ADD CONSTRAINT goal_table_pkey PRIMARY KEY (goal_key);

ALTER TABLE public.game_mode_table ADD CONSTRAINT game_mode_table_pkey PRIMARY KEY (game_mode_id);

ALTER TABLE public.help_key_table ADD CONSTRAINT help_key_table_pkey PRIMARY KEY (one);

ALTER TABLE public.help_article_table ADD CONSTRAINT help_article_table_pkey PRIMARY KEY (slug);

ALTER TABLE public.help_status_table ADD CONSTRAINT help_status_table_pkey PRIMARY KEY (status_id);

ALTER TABLE public.help_look_table ADD CONSTRAINT help_look_table_pkey PRIMARY KEY (look_id);

ALTER TABLE public.help_agent_table ADD CONSTRAINT help_agent_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.tell_us_line_table ADD CONSTRAINT tell_us_line_table_pkey PRIMARY KEY (line_id);

ALTER TABLE public.open_wait_table ADD CONSTRAINT open_wait_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.age_table ADD CONSTRAINT age_table_pkey PRIMARY KEY (age_id);

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_pkey PRIMARY KEY (tell_id);

ALTER TABLE public.payment_details_table ADD CONSTRAINT payment_details_table_pkey PRIMARY KEY (payment_details_id);

ALTER TABLE public.picture_desk_table ADD CONSTRAINT picture_desk_table_pkey PRIMARY KEY (choice_id);

ALTER TABLE public.content_translation_table ADD CONSTRAINT content_translation_table_pkey PRIMARY KEY (translation_id);

ALTER TABLE public.topic_count_table ADD CONSTRAINT topic_count_table_pkey PRIMARY KEY (topics_id);

ALTER TABLE public.verify_request_table ADD CONSTRAINT verify_request_table_pkey PRIMARY KEY (verify_request_id);

ALTER TABLE public.user_engagement_progress_table ADD CONSTRAINT user_engagement_progress_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.verified_table ADD CONSTRAINT verified_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.wallet_balance_table ADD CONSTRAINT wallet_balance_table_pkey PRIMARY KEY (payment_wallet_id);

ALTER TABLE public.feed_mark_table ADD CONSTRAINT feed_mark_table_pkey PRIMARY KEY (users_id, share_quiz_id, kind);

ALTER TABLE public.feed_taste_table ADD CONSTRAINT feed_taste_table_pkey PRIMARY KEY (users_id, feed_topic);

ALTER TABLE public.feed_seen_table ADD CONSTRAINT feed_seen_table_pkey PRIMARY KEY (users_id, share_question_id);

ALTER TABLE public.redirect_consume_table ADD CONSTRAINT redirect_consume_table_pkey PRIMARY KEY (redirect_consume_id);

ALTER TABLE public.feed_search_table ADD CONSTRAINT feed_search_table_pkey PRIMARY KEY (share_quiz_id);

ALTER TABLE public.feed_quiz_table ADD CONSTRAINT feed_quiz_table_pkey PRIMARY KEY (share_quiz_id);

ALTER TABLE public.first_game_table ADD CONSTRAINT first_game_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.pools_question_table ADD CONSTRAINT pools_question_table_pkey PRIMARY KEY (pools_question_id);

ALTER TABLE public.feed_setting_table ADD CONSTRAINT feed_setting_table_pkey PRIMARY KEY (one);

ALTER TABLE public.label_worker_table ADD CONSTRAINT label_worker_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.redeem_code_table ADD CONSTRAINT redeem_code_table_pkey PRIMARY KEY (redeem_code_id);

ALTER TABLE public.label_ticket_table ADD CONSTRAINT label_ticket_table_pkey PRIMARY KEY (ticket_id);

ALTER TABLE public.redeemable_table ADD CONSTRAINT redeemable_table_pkey PRIMARY KEY (redeemable_id);

ALTER TABLE public.income_ledger_table ADD CONSTRAINT income_ledger_table_pkey PRIMARY KEY (entry_id);

ALTER TABLE public.feed_event_table ADD CONSTRAINT feed_event_table_pkey PRIMARY KEY (event_id);

ALTER TABLE public.client_error_table ADD CONSTRAINT client_error_table_pkey PRIMARY KEY (error_day, app, fingerprint);

ALTER TABLE public.gift_claim_table ADD CONSTRAINT gift_claim_table_pkey PRIMARY KEY (gift_id, users_id);

ALTER TABLE public.gift_code_table ADD CONSTRAINT gift_code_table_pkey PRIMARY KEY (gift_id);

ALTER TABLE public.advert_report_table ADD CONSTRAINT advert_report_table_pkey PRIMARY KEY (campaign_id, users_id);

ALTER TABLE public.daily_fact_table ADD CONSTRAINT daily_fact_table_pkey PRIMARY KEY (daily_fact_id);

ALTER TABLE public.payment_wallet_table ADD CONSTRAINT payment_wallet_table_pkey PRIMARY KEY (payment_wallet_id);

ALTER TABLE public.payment_method_table ADD CONSTRAINT payment_method_table_pkey PRIMARY KEY (payment_method_id);

ALTER TABLE public.ad_account_ledger_table ADD CONSTRAINT ad_account_ledger_table_pkey PRIMARY KEY (entry_id);

ALTER TABLE public.credit_treasury_ledger_table ADD CONSTRAINT credit_treasury_ledger_table_pkey PRIMARY KEY (entry_id);

ALTER TABLE public.ad_account_table ADD CONSTRAINT ad_account_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.payment_profile_table ADD CONSTRAINT payment_profile_table_pkey PRIMARY KEY (payment_profile_id);

ALTER TABLE public.prize_hold_table ADD CONSTRAINT prize_hold_table_pkey PRIMARY KEY (prize_hold_id);

ALTER TABLE public.reminder_table ADD CONSTRAINT reminder_table_pkey PRIMARY KEY (users_id);

ALTER TABLE public.credit_treasury_table ADD CONSTRAINT credit_treasury_table_pkey PRIMARY KEY (currency);

ALTER TABLE public.question_bank_draft_table ADD CONSTRAINT question_bank_draft_table_pkey PRIMARY KEY (bank_draft_id);

ALTER TABLE public.practice_answer_table ADD CONSTRAINT practice_answer_table_pkey PRIMARY KEY (practice_round_id, "position");

ALTER TABLE public.platform_config_table ADD CONSTRAINT platform_config_table_pkey PRIMARY KEY (config_key);

ALTER TABLE public.practice_round_table ADD CONSTRAINT practice_round_table_pkey PRIMARY KEY (practice_round_id);

ALTER TABLE public.redeem_code_rule_table ADD CONSTRAINT redeem_code_rule_table_pkey PRIMARY KEY (redeem_code_rule_id);

ALTER TABLE public.mission_progress_table ADD CONSTRAINT mission_progress_table_pkey PRIMARY KEY (mission_progress_id);

ALTER TABLE public.question_bank_topic_table ADD CONSTRAINT question_bank_topic_table_pkey PRIMARY KEY (bank_topic_id);

ALTER TABLE public.level_credit_table ADD CONSTRAINT level_credit_table_pkey PRIMARY KEY (users_id, level);

ALTER TABLE public.achievements_progress_table ADD CONSTRAINT achievements_progress_table_pkey PRIMARY KEY (achievements_progress_id);

ALTER TABLE public.push_device_table ADD CONSTRAINT push_device_table_pkey PRIMARY KEY (push_device_id);

ALTER TABLE public.share_reward_winner_table ADD CONSTRAINT share_reward_winner_table_pkey PRIMARY KEY (share_quiz_id, users_id);

ALTER TABLE public.share_reward_table ADD CONSTRAINT share_reward_table_pkey PRIMARY KEY (share_quiz_id);

ALTER TABLE public.contributor_earning_table ADD CONSTRAINT contributor_earning_table_pkey PRIMARY KEY (contributor_earning_id);

ALTER TABLE public.seat_device_table ADD CONSTRAINT seat_device_table_pkey PRIMARY KEY (pools_id, users_id);

ALTER TABLE public.share_question_table ADD CONSTRAINT share_question_table_share_quiz_id_share_question_position_key UNIQUE (share_quiz_id, share_question_position);

ALTER TABLE public.notification_table ADD CONSTRAINT notification_table_users_id_once_key_key UNIQUE (users_id, once_key);

ALTER TABLE public.giveback_table ADD CONSTRAINT giveback_table_code_key UNIQUE (giveback_code);

ALTER TABLE public.question_time_table ADD CONSTRAINT question_time_table_question_time_value_key UNIQUE (question_time_value);

ALTER TABLE public.personalized_table ADD CONSTRAINT personalized_table_users_id_topics_id_key UNIQUE (users_id, topics_id);

ALTER TABLE public.pools_members_table ADD CONSTRAINT pools_members_table_redeemable_id_key UNIQUE (redeemable_id);

ALTER TABLE public.tell_us_line_table ADD CONSTRAINT tell_us_line_table_picture_key UNIQUE (picture);

ALTER TABLE public.pools_members_table ADD CONSTRAINT pools_members_table_transaction_id_key UNIQUE (transaction_id);

ALTER TABLE public.topic_category_table ADD CONSTRAINT topic_category_table_sort_created_at_key UNIQUE (sort_created_id);

ALTER TABLE public.topic_category_table ADD CONSTRAINT topic_category_table_sort_id_key UNIQUE (sort_updated_id);

ALTER TABLE public.question_tracker_table ADD CONSTRAINT unique_question_user UNIQUE (pools_question_id, users_id);

ALTER TABLE public.topic_settings_table ADD CONSTRAINT topic_settings_table_sort_created_id_key UNIQUE (sort_created_id);

ALTER TABLE public.topic_settings_table ADD CONSTRAINT topic_settings_table_sort_updated_id_key UNIQUE (sort_updated_id);

ALTER TABLE public.question_correction_table ADD CONSTRAINT question_correction_table_questions_id_key UNIQUE (questions_id);

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_tell_no_key UNIQUE (tell_no);

ALTER TABLE public.users_table ADD CONSTRAINT users_table_users_username_key UNIQUE (users_username);

ALTER TABLE public.pools_members_table ADD CONSTRAINT unique_pool_member UNIQUE (pools_id, users_id);

ALTER TABLE public.topics_table ADD CONSTRAINT topics_table_sort_created_id_key UNIQUE (sort_created_id);

ALTER TABLE public.topics_table ADD CONSTRAINT topics_table_sort_id_key UNIQUE (sort_updated_id);

ALTER TABLE public.gift_code_table ADD CONSTRAINT gift_code_table_code_key UNIQUE (code);

ALTER TABLE public.invite_earning_table ADD CONSTRAINT invite_earning_table_pools_id_friend_key UNIQUE (pools_id, friend);

ALTER TABLE public.questions_table ADD CONSTRAINT questions_table_sort_created_at_key UNIQUE (sort_created_id);

ALTER TABLE public.share_option_table ADD CONSTRAINT share_option_table_share_question_id_share_option_position_key UNIQUE (share_question_id, share_option_position);

ALTER TABLE public.share_quiz_table ADD CONSTRAINT share_quiz_table_share_quiz_code_key UNIQUE (share_quiz_code);

ALTER TABLE public.question_correction_pay_table ADD CONSTRAINT question_correction_pay_table_correction_id_pools_id_users__key UNIQUE (correction_id, pools_id, users_id);

ALTER TABLE public.redeem_code_table ADD CONSTRAINT redeem_code_table_sort_created_id_key UNIQUE (sort_created_id);

ALTER TABLE public.challenge_table ADD CONSTRAINT challenge_table_challenge_rank_key UNIQUE (challenge_rank);

ALTER TABLE public.mission_progress_table ADD CONSTRAINT mission_progress_table_users_id_mission_id_key UNIQUE (users_id, mission_id);

ALTER TABLE public.daily_fact_table ADD CONSTRAINT daily_fact_table_daily_fact_number_key UNIQUE (daily_fact_number);

ALTER TABLE public.guardian_consent_table ADD CONSTRAINT guardian_consent_table_token_hash_key UNIQUE (token_hash);

ALTER TABLE public._unused_category_group_table ADD CONSTRAINT category_group_table_sort_created_id_key UNIQUE (sort_created_id);

ALTER TABLE public.questions_table ADD CONSTRAINT questions_table_sort_id_key UNIQUE (sort_updated_id);

ALTER TABLE public.share_group_table ADD CONSTRAINT share_group_table_share_group_code_key UNIQUE (share_group_code);

ALTER TABLE public.achievements_progress_table ADD CONSTRAINT achievements_progress_table_users_id_mission_id_key UNIQUE (users_id, achievements_id);

ALTER TABLE public.daily_streaks_table ADD CONSTRAINT daily_streaks_table_2_users_id_streak_date_key UNIQUE (users_id, streak_date);

ALTER TABLE public._unused_category_group_table ADD CONSTRAINT category_group_table_sort_id_key UNIQUE (sort_updated_id);

ALTER TABLE public.language_table ADD CONSTRAINT language_table_language_code_key UNIQUE (language_code);

ALTER TABLE public.redirect_link_table ADD CONSTRAINT redirect_link_table_redirect_link_value_key UNIQUE (redirect_link_value);

ALTER TABLE public.prize_hold_table ADD CONSTRAINT prize_hold_table_pools_id_users_id_key UNIQUE (pools_id, users_id);

ALTER TABLE public.share_attempt_table ADD CONSTRAINT share_attempt_table_share_quiz_id_share_attempt_player_key UNIQUE (share_quiz_id, share_attempt_player);

ALTER TABLE public.hunt_code_table ADD CONSTRAINT hunt_code_table_code_hash_key UNIQUE (code_hash);

ALTER TABLE public.pools_table ADD CONSTRAINT pools_table_pools_code_key UNIQUE (pools_code);

ALTER TABLE public.newsletter_table ADD CONSTRAINT newsletter_table_email_key UNIQUE (newsletter_email);

ALTER TABLE public.push_device_table ADD CONSTRAINT push_device_table_address_key UNIQUE (address);

ALTER TABLE public.flutterwave_customer_table ADD CONSTRAINT flutterwave_customer_table_customer_id_key UNIQUE (customer_id);

ALTER TABLE public.features_table ADD CONSTRAINT features_table_features_checker_key UNIQUE (features_checker);

ALTER TABLE public.label_ticket_table ADD CONSTRAINT label_ticket_table_users_id_questions_id_key UNIQUE (users_id, questions_id);

ALTER TABLE public.roles_table ADD CONSTRAINT roles_table_roles_checker_key UNIQUE (roles_checker);

ALTER TABLE public.question_bank_topic_table ADD CONSTRAINT question_bank_topic_table_bank_topic_name_key UNIQUE (bank_topic_name);

ALTER TABLE public.answer_report_table ADD CONSTRAINT answer_report_table_questions_id_users_id_key UNIQUE (questions_id, users_id);

ALTER TABLE public.credit_treasury_ledger_table ADD CONSTRAINT credit_treasury_ledger_table_kind_check CHECK ((kind = ANY (ARRAY['fund'::text, 'mint'::text, 'spend'::text, 'expire'::text, 'void'::text, 'return'::text])));

ALTER TABLE public.engagement_levels_table ADD CONSTRAINT check_positive_points CHECK (((engagement_levels_max_points IS NULL) OR (engagement_levels_max_points >= (0)::numeric)));

ALTER TABLE public.fraud_logs ADD CONSTRAINT fraud_logs_action_check CHECK ((action = ANY (ARRAY['join_pool'::text, 'submit_question'::text, 'withdraw'::text])));

ALTER TABLE public.suspicious_activities ADD CONSTRAINT suspicious_activities_severity_check CHECK ((severity = ANY (ARRAY['low'::text, 'medium'::text, 'high'::text, 'critical'::text])));

ALTER TABLE public.suspicious_activities ADD CONSTRAINT suspicious_activities_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'reviewed'::text, 'resolved'::text, 'false_positive'::text])));

ALTER TABLE public.transaction_table ADD CONSTRAINT transaction_ledger_status_check CHECK ((transaction_ledger_status = ANY (ARRAY['pending'::text, 'written'::text, 'failed'::text])));

ALTER TABLE public.count_roll_table ADD CONSTRAINT count_roll_table_one_check CHECK (one);

ALTER TABLE public.ip_geo_cache ADD CONSTRAINT ip_geo_cache_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'ok'::text, 'failed'::text])));

ALTER TABLE public.topic_category_table ADD CONSTRAINT topic_category_table_visibility_check CHECK ((visibility = ANY (ARRAY['public'::text, 'private'::text])));

ALTER TABLE public.topics_table ADD CONSTRAINT topics_table_visibility_check CHECK ((visibility = ANY (ARRAY['public'::text, 'private'::text])));

ALTER TABLE public.questions_table ADD CONSTRAINT questions_table_visibility_check CHECK ((visibility = ANY (ARRAY['public'::text, 'private'::text])));

ALTER TABLE public.users_table ADD CONSTRAINT users_translation_language_differs CHECK (((translation_language_id IS NULL) OR (translation_language_id <> language_id)));

ALTER TABLE public.role_requirements ADD CONSTRAINT role_requirements_role_requirements_route_check CHECK ((role_requirements_route = ANY (ARRAY['RoleRoute.signup'::text, 'RoleRoute.earn'::text, 'RoleRoute.verify'::text, 'RoleRoute.invite'::text])));

ALTER TABLE public.role_requirements ADD CONSTRAINT role_requirements_role_requirements_rules_check CHECK ((jsonb_typeof(role_requirements_rules) = 'array'::text));

ALTER TABLE public.content_translation_table ADD CONSTRAINT content_translation_table_kind_check CHECK ((kind = ANY (ARRAY['question'::text, 'topic'::text, 'category'::text])));

ALTER TABLE public.giveback_table ADD CONSTRAINT giveback_unit_amount_positive CHECK ((giveback_unit_amount > (0)::numeric));

ALTER TABLE public.giveback_table ADD CONSTRAINT giveback_total_usage_positive CHECK ((giveback_total_usage > 0));

ALTER TABLE public.role_grants ADD CONSTRAINT role_grants_role_grants_reason_check CHECK ((role_grants_reason = ANY (ARRAY['RoleGrant.earned'::text, 'RoleGrant.verified'::text, 'RoleGrant.invited'::text])));

ALTER TABLE public.role_grants ADD CONSTRAINT role_grants_role_grants_note_check CHECK ((length(role_grants_note) <= 1000));

ALTER TABLE public.role_requests ADD CONSTRAINT role_requests_role_requests_status_check CHECK ((role_requests_status = ANY (ARRAY['RoleRequest.pending'::text, 'RoleRequest.approved'::text, 'RoleRequest.rejected'::text])));

ALTER TABLE public.role_requests ADD CONSTRAINT role_requests_role_requests_note_check CHECK ((length(role_requests_note) <= 1000));

ALTER TABLE public.role_requests ADD CONSTRAINT role_requests_role_requests_decision_note_check CHECK ((length(role_requests_decision_note) <= 1000));

ALTER TABLE public.feed_subject_taste_table ADD CONSTRAINT feed_subject_taste_table_weight_check CHECK (((weight >= ('-4'::integer)::numeric) AND (weight <= (10)::numeric)));

ALTER TABLE public.geo_blocklist ADD CONSTRAINT geo_blocklist_block_type_check CHECK ((block_type = ANY (ARRAY['ip'::text, 'country'::text, 'state'::text])));

ALTER TABLE public.geo_blocklist ADD CONSTRAINT geo_blocklist_shape CHECK ((((block_type = 'ip'::text) AND (cidr_range IS NOT NULL) AND (country_code IS NULL) AND (state_code IS NULL)) OR ((block_type = 'country'::text) AND (country_code IS NOT NULL) AND (cidr_range IS NULL) AND (state_code IS NULL)) OR ((block_type = 'state'::text) AND (country_code IS NOT NULL) AND (state_code IS NOT NULL) AND (cidr_range IS NULL))));

ALTER TABLE public.answer_report_table ADD CONSTRAINT answer_report_table_reason_check CHECK ((reason = ANY (ARRAY['Report.wrong_answer'::text, 'Report.two_answers'::text, 'Report.out_of_date'::text, 'Report.unclear'::text, 'Report.other'::text])));

ALTER TABLE public.answer_report_table ADD CONSTRAINT answer_report_table_note_check CHECK (((note IS NULL) OR (length(note) <= 300)));

ALTER TABLE public.answer_report_table ADD CONSTRAINT answer_report_table_report_status_check CHECK ((report_status = ANY (ARRAY['open'::text, 'upheld'::text, 'dismissed'::text])));

ALTER TABLE public.question_correction_pay_table ADD CONSTRAINT question_correction_pay_table_pay_status_check CHECK ((pay_status = ANY (ARRAY['paid'::text, 'skipped_hold'::text, 'failed'::text])));

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_campaign_table_placement_check CHECK ((placement = ANY (ARRAY['rewarded'::text, 'home_banner'::text, 'tonight_sponsor'::text, 'between_rounds'::text])));

ALTER TABLE public.share_quiz_table ADD CONSTRAINT share_quiz_table_share_quiz_title_check CHECK (((char_length(share_quiz_title) >= 3) AND (char_length(share_quiz_title) <= 80)));

ALTER TABLE public.share_quiz_table ADD CONSTRAINT share_quiz_table_share_quiz_seconds_check CHECK (((share_quiz_seconds >= 10) AND (share_quiz_seconds <= 60)));

ALTER TABLE public.share_quiz_table ADD CONSTRAINT share_quiz_table_share_quiz_status_check CHECK ((share_quiz_status = ANY (ARRAY['open'::text, 'closed'::text, 'hidden'::text])));

ALTER TABLE public.share_question_table ADD CONSTRAINT share_question_table_share_question_body_check CHECK (((char_length(share_question_body) >= 1) AND (char_length(share_question_body) <= 160)));

ALTER TABLE public.share_option_table ADD CONSTRAINT share_option_table_share_option_body_check CHECK (((char_length(share_option_body) >= 1) AND (char_length(share_option_body) <= 80)));

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_campaign_table_view_seconds_check CHECK (((view_seconds >= 5) AND (view_seconds <= 60)));

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_campaign_table_reward_per_view_check CHECK ((reward_per_view >= (0)::numeric));

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_campaign_table_per_user_daily_check CHECK (((per_user_daily >= 1) AND (per_user_daily <= 50)));

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_campaign_table_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'live'::text, 'paused'::text, 'ended'::text])));

ALTER TABLE public.guardian_consent_table ADD CONSTRAINT guardian_consent_table_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'declined'::text, 'withdrawn'::text, 'replaced'::text])));

ALTER TABLE public.feed_topic_table ADD CONSTRAINT feed_topic_table_feed_topic_check CHECK ((feed_topic ~ '^[a-z]{2,20}$'::text));

ALTER TABLE public.hunt_table ADD CONSTRAINT hunt_table_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'live'::text, 'paused'::text, 'ended'::text])));

ALTER TABLE public.hunt_code_table ADD CONSTRAINT hunt_code_table_reward_check CHECK ((reward > (0)::numeric));

ALTER TABLE public.hunt_code_table ADD CONSTRAINT hunt_code_table_max_finds_check CHECK ((max_finds > 0));

ALTER TABLE public.share_comment_table ADD CONSTRAINT share_comment_table_share_comment_body_check CHECK (((char_length(share_comment_body) >= 1) AND (char_length(share_comment_body) <= 280)));

ALTER TABLE public.share_comment_table ADD CONSTRAINT share_comment_table_share_comment_hidden_by_check CHECK ((share_comment_hidden_by = ANY (ARRAY['author'::text, 'maker'::text, 'reports'::text])));

ALTER TABLE public.friend_table ADD CONSTRAINT friend_table_friend_status_check CHECK ((friend_status = ANY (ARRAY['pending'::text, 'active'::text])));

ALTER TABLE public.friend_table ADD CONSTRAINT friend_table_friend_source_check CHECK ((friend_source = ANY (ARRAY['referral'::text, 'request'::text])));

ALTER TABLE public.friend_table ADD CONSTRAINT friend_table_check CHECK ((friend_low < friend_high));

ALTER TABLE public.play_credit_hold_table ADD CONSTRAINT play_credit_hold_table_amount_check CHECK ((amount > (0)::numeric));

ALTER TABLE public.question_draft_log_table ADD CONSTRAINT question_draft_log_table_drafts_check CHECK (((drafts >= 0) AND (drafts <= 10)));

ALTER TABLE public.invite_earning_table ADD CONSTRAINT invite_earning_table_amount_check CHECK ((amount > (0)::numeric));

ALTER TABLE public.invite_bonus_table ADD CONSTRAINT invite_bonus_table_kind_check CHECK ((kind = ANY (ARRAY['first_quiz'::text, 'first_deposit'::text])));

ALTER TABLE public.share_group_table ADD CONSTRAINT share_group_table_share_group_name_check CHECK (((char_length(share_group_name) >= 3) AND (char_length(share_group_name) <= 60)));

ALTER TABLE public.content_translation_table ADD CONSTRAINT content_translation_table_check CHECK ((into_code <> from_code));

ALTER TABLE public.contributor_earning_table ADD CONSTRAINT contributor_earning_table_amount_check CHECK ((amount > (0)::numeric));

ALTER TABLE public.feed_quiz_table ADD CONSTRAINT feed_quiz_table_locale_check CHECK ((locale ~ '^[a-z]{2}$'::text));

ALTER TABLE public.share_reward_table ADD CONSTRAINT share_reward_table_kind_check CHECK ((kind = ANY (ARRAY['cash'::text, 'credit'::text])));

ALTER TABLE public.share_reward_table ADD CONSTRAINT share_reward_table_amount_each_check CHECK ((amount_each >= (50)::numeric));

ALTER TABLE public.share_reward_table ADD CONSTRAINT share_reward_table_winners_check CHECK (((winners >= 1) AND (winners <= 500)));

ALTER TABLE public.share_reward_table ADD CONSTRAINT share_reward_table_pass_pct_check CHECK (((pass_pct >= 50) AND (pass_pct <= 100)));

ALTER TABLE public.share_reward_table ADD CONSTRAINT share_reward_table_status_check CHECK ((status = ANY (ARRAY['funded'::text, 'closed'::text])));

ALTER TABLE public.share_reward_winner_table ADD CONSTRAINT share_reward_winner_table_status_check CHECK ((status = ANY (ARRAY['paid'::text, 'pending'::text, 'expired'::text, 'failed'::text])));

ALTER TABLE public.push_device_table ADD CONSTRAINT push_device_table_kind_check CHECK ((kind = ANY (ARRAY['web'::text, 'app'::text])));

ALTER TABLE public.question_bank_topic_table ADD CONSTRAINT question_bank_topic_table_bank_topic_group_check CHECK ((bank_topic_group = ANY (ARRAY['school'::text, 'nigeria'::text, 'general'::text])));

ALTER TABLE public.question_bank_topic_table ADD CONSTRAINT question_bank_topic_table_bank_topic_review_check CHECK ((bank_topic_review = ANY (ARRAY['sample'::text, 'full'::text, 'approved'::text])));

ALTER TABLE public.questions_table ADD CONSTRAINT questions_bank_check CHECK ((questions_bank = ANY (ARRAY['paid'::text, 'practice'::text])));

ALTER TABLE public.question_bank_draft_table ADD CONSTRAINT question_bank_draft_table_bank_draft_review_check CHECK ((bank_draft_review = ANY (ARRAY['waiting'::text, 'approved'::text, 'fixed'::text, 'rejected'::text])));

ALTER TABLE public.prize_hold_table ADD CONSTRAINT prize_hold_table_hold_status_check CHECK ((hold_status = ANY (ARRAY['held'::text, 'released'::text, 'voided'::text])));

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_pricing_ok CHECK ((pricing = ANY (ARRAY['view'::text, 'tap'::text])));

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_review_ok CHECK ((review_status = ANY (ARRAY['waiting'::text, 'approved'::text, 'rejected'::text])));

ALTER TABLE public.advert_campaign_table ADD CONSTRAINT advert_category_ok CHECK (((category IS NULL) OR (category = ANY (ARRAY['game'::text, 'app'::text, 'website'::text, 'socials'::text, 'product'::text, 'event'::text]))));

ALTER TABLE public.ad_account_table ADD CONSTRAINT ad_account_table_balance_check CHECK ((balance >= (0)::numeric));

ALTER TABLE public.credit_treasury_ledger_table ADD CONSTRAINT credit_treasury_ledger_table_amount_check CHECK ((amount > (0)::numeric));

ALTER TABLE public.credit_pot_table ADD CONSTRAINT credit_pot_table_balance_check CHECK ((balance >= (0)::numeric));

ALTER TABLE public.ad_account_ledger_table ADD CONSTRAINT ad_account_ledger_table_kind_check CHECK ((kind = ANY (ARRAY['fund'::text, 'spend'::text, 'return'::text])));

ALTER TABLE public.ad_account_ledger_table ADD CONSTRAINT ad_account_ledger_table_amount_check CHECK ((amount > (0)::numeric));

ALTER TABLE public.gift_code_table ADD CONSTRAINT gift_code_table_unit_check CHECK ((unit > (0)::numeric));

ALTER TABLE public.gift_code_table ADD CONSTRAINT gift_code_table_max_claims_check CHECK ((max_claims > 0));

ALTER TABLE public.gift_code_table ADD CONSTRAINT gift_code_table_status_check CHECK ((status = ANY (ARRAY['live'::text, 'ended'::text])));

ALTER TABLE public.client_error_table ADD CONSTRAINT client_error_table_app_check CHECK ((app = ANY (ARRAY['web'::text, 'android'::text, 'ios'::text])));

ALTER TABLE public.income_ledger_table ADD CONSTRAINT income_ledger_table_kind_check CHECK ((kind = ANY (ARRAY['income'::text, 'spend'::text])));

ALTER TABLE public.income_ledger_table ADD CONSTRAINT income_ledger_table_amount_check CHECK ((amount > (0)::numeric));

ALTER TABLE public.label_ticket_table ADD CONSTRAINT label_ticket_table_answer_check CHECK ((answer = ANY (ARRAY['right'::text, 'wrong'::text, 'unsure'::text])));

ALTER TABLE public.feed_setting_table ADD CONSTRAINT feed_setting_table_one_check CHECK (one);

ALTER TABLE public.first_game_table ADD CONSTRAINT first_game_table_kind_check CHECK ((kind = ANY (ARRAY['free'::text, 'half'::text])));

ALTER TABLE public.first_game_table ADD CONSTRAINT first_game_table_amount_check CHECK ((amount > (0)::numeric));

ALTER TABLE public.feed_taste_table ADD CONSTRAINT feed_taste_table_weight_check CHECK (((weight >= ('-4'::integer)::numeric) AND (weight <= (10)::numeric)));

ALTER TABLE public.feed_mark_table ADD CONSTRAINT feed_mark_table_kind_check CHECK ((kind = ANY (ARRAY['like'::text, 'save'::text, 'share'::text, 'play'::text, 'hide'::text, 'report'::text])));

ALTER TABLE public.feed_mark_table ADD CONSTRAINT feed_mark_table_note_check CHECK ((char_length(note) <= 200));

ALTER TABLE public.share_question_table ADD CONSTRAINT share_question_table_share_question_note_check CHECK ((char_length(share_question_note) <= 240));

ALTER TABLE public.question_bank_draft_table ADD CONSTRAINT question_bank_draft_table_bank_draft_feed_check CHECK ((bank_draft_feed = ANY (ARRAY['good'::text, 'used'::text, 'no'::text])));

ALTER TABLE public.verified_table ADD CONSTRAINT verified_table_kind_check CHECK ((kind = ANY (ARRAY['person'::text, 'business'::text])));

ALTER TABLE public.verified_table ADD CONSTRAINT verified_table_ended_why_check CHECK ((ended_why = ANY (ARRAY['name'::text, 'examiner'::text])));

ALTER TABLE public.verify_request_table ADD CONSTRAINT verify_request_table_kind_check CHECK ((kind = ANY (ARRAY['person'::text, 'business'::text])));

ALTER TABLE public.verify_request_table ADD CONSTRAINT verify_request_table_status_check CHECK ((status = ANY (ARRAY['waiting'::text, 'approved'::text, 'declined'::text, 'withdrawn'::text])));

ALTER TABLE public.verify_request_table ADD CONSTRAINT verify_request_table_reason_check CHECK ((reason = ANY (ARRAY['link'::text, 'name'::text, 'number'::text, 'other'::text])));

ALTER TABLE public.content_translation_table ADD CONSTRAINT content_translation_table_state_check CHECK ((state = ANY (ARRAY['taken'::text, 'waiting'::text, 'approved'::text, 'refused'::text, 'left'::text])));

ALTER TABLE public.feed_quiz_table ADD CONSTRAINT feed_quiz_table_scene_check CHECK ((scene ~ '^[a-z]{2,20}(-[0-9a-z]{2})?$'::text));

ALTER TABLE public.feed_quiz_table ADD CONSTRAINT feed_quiz_table_beat_check CHECK ((beat ~ '^[a-z]{2,20}(-[0-9a-z]{2})?$'::text));

ALTER TABLE public.picture_desk_table ADD CONSTRAINT picture_desk_table_kind_check CHECK ((kind = ANY (ARRAY['place'::text, 'word'::text])));

ALTER TABLE public.picture_desk_table ADD CONSTRAINT picture_desk_table_key_check CHECK (((char_length(key) >= 2) AND (char_length(key) <= 80)));

ALTER TABLE public.tell_us_line_table ADD CONSTRAINT tell_us_line_table_body_check CHECK ((char_length(body) <= 2000));

ALTER TABLE public.picture_desk_table ADD CONSTRAINT picture_desk_table_picture_check CHECK (((picture ~ '^[a-z]{2,20}(-[0-9a-z]{2})?$'::text) OR (picture ~ '^https://iewqfmkngcgayxbbnpiz[.]supabase[.]co/storage/v1/object/public/pictures/[0-9a-f-]{36}/[0-9a-f-]{36}[.](jpg|webp|png)$'::text)));

ALTER TABLE public.picture_desk_table ADD CONSTRAINT picture_desk_table_beat_check CHECK ((beat ~ '^[a-z]{2,20}-[0-9a-z]{2}$'::text));

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_reply_email_check CHECK ((char_length(reply_email) <= 200));

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_kind_check CHECK ((kind = ANY (ARRAY['broken'::text, 'money'::text, 'question'::text, 'idea'::text])));

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_state_check CHECK ((state = ANY (ARRAY['open'::text, 'asked'::text, 'done'::text])));

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_stars_check CHECK (((stars >= 1) AND (stars <= 5)));

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_check CHECK (((users_id IS NOT NULL) OR (about IS NULL)));

ALTER TABLE public.tell_us_line_table ADD CONSTRAINT tell_us_line_table_check CHECK (((body <> ''::text) OR (picture IS NOT NULL)));

ALTER TABLE public.tell_us_line_table ADD CONSTRAINT tell_us_line_table_check1 CHECK ((team OR (NOT note)));

ALTER TABLE public.help_agent_table ADD CONSTRAINT help_agent_table_shown_name_check CHECK (((char_length(shown_name) >= 2) AND (char_length(shown_name) <= 30)));

ALTER TABLE public.help_status_table ADD CONSTRAINT help_status_table_level_check CHECK ((level = ANY (ARRAY['slow'::text, 'down'::text])));

ALTER TABLE public.help_article_table ADD CONSTRAINT help_article_table_slug_check CHECK ((slug ~ '^[a-z0-9-]{3,60}$'::text));

ALTER TABLE public.help_article_table ADD CONSTRAINT help_article_table_topic_check CHECK ((topic = ANY (ARRAY['money'::text, 'play'::text, 'account'::text, 'share'::text])));

ALTER TABLE public.help_key_table ADD CONSTRAINT help_key_table_one_check CHECK (one);

ALTER TABLE public.goal_table ADD CONSTRAINT goal_table_kind_check CHECK ((kind = ANY (ARRAY['start'::text, 'day'::text, 'week'::text, 'badge'::text])));

ALTER TABLE public.goal_table ADD CONSTRAINT goal_table_check CHECK (((cardinality(steps) = cardinality(stars)) AND (cardinality(steps) =
CASE
    WHEN (kind = 'badge'::text) THEN 4
    ELSE 1
END)));

ALTER TABLE public.challenge_table ADD CONSTRAINT challenge_table_challenge_ladder_check CHECK (((challenge_ladder >= (0)::numeric) AND (challenge_ladder <= (80)::numeric)));

ALTER TABLE public.staff_table ADD CONSTRAINT staff_table_jobs_check CHECK ((jobs <@ ARRAY['creators'::text, 'questions'::text, 'adverts'::text, 'numbers'::text]));

ALTER TABLE public.grow_link_table ADD CONSTRAINT grow_link_table_slug_check CHECK ((slug ~ '^[a-z0-9][a-z0-9-]{1,29}$'::text));

ALTER TABLE public.grow_link_table ADD CONSTRAINT grow_link_table_name_check CHECK (((char_length(name) >= 2) AND (char_length(name) <= 60)));

ALTER TABLE public.grow_play_table ADD CONSTRAINT grow_play_table_play_check CHECK ((play = ANY (ARRAY['share_again'::text, 'make_one'::text, 'how_is_it'::text])));

ALTER TABLE public.grow_play_table ADD CONSTRAINT grow_play_table_mode_check CHECK ((mode = ANY (ARRAY['off'::text, 'ask'::text, 'auto'::text])));

ALTER TABLE public.reel_table ADD CONSTRAINT reel_table_reel_check CHECK ((reel ~ '^[a-z0-9][a-z0-9-]{1,39}$'::text));

ALTER TABLE public.reel_table ADD CONSTRAINT reel_table_title_check CHECK (((char_length(title) >= 2) AND (char_length(title) <= 80)));

ALTER TABLE public.grow_play_table ADD CONSTRAINT grow_play_table_per_day_check CHECK (((per_day >= 1) AND (per_day <= 5000)));

ALTER TABLE public.grow_run_table ADD CONSTRAINT grow_run_table_state_check CHECK ((state = ANY (ARRAY['waiting'::text, 'sent'::text, 'no'::text, 'late'::text])));

ALTER TABLE public.feed_quiz_table ADD CONSTRAINT feed_quiz_table_style_check CHECK ((style = ANY (ARRAY['quick'::text, 'blind'::text, 'climb'::text, 'fire'::text])));

ALTER TABLE public.story_end_table ADD CONSTRAINT story_end_table_story_check CHECK ((story ~ '^[a-z0-9-]{2,40}$'::text));

ALTER TABLE public.story_end_table ADD CONSTRAINT story_end_table_ending_check CHECK ((ending ~ '^[a-z0-9-]{1,40}$'::text));

ALTER TABLE public.grow_link_table ADD CONSTRAINT grow_link_table_goes_check CHECK (((goes = ANY (ARRAY['/'::text, '/play'::text, '/practise'::text, '/try/quiz'::text, '/tonight'::text, '/story'::text])) OR (goes ~ '^/story/[a-z0-9-]{2,40}$'::text)));

ALTER TABLE public.reel_table ADD CONSTRAINT reel_table_kind_check CHECK ((kind = ANY (ARRAY['story'::text, 'meme'::text, 'explainer'::text, 'challenge'::text, 'choice'::text, 'chat'::text, 'riddle'::text, 'other'::text])));

ALTER TABLE public.reel_table ADD CONSTRAINT reel_table_caption_check CHECK ((char_length(caption) <= 2200));

ALTER TABLE public.reel_table ADD CONSTRAINT reel_table_goes_check CHECK ((goes ~ '^/[a-z0-9/-]{0,60}$'::text));

ALTER TABLE public.reel_table ADD CONSTRAINT reel_table_seconds_check CHECK (((seconds >= (1)::numeric) AND (seconds <= (900)::numeric)));

ALTER TABLE public.reel_post_table ADD CONSTRAINT reel_post_table_check CHECK (((reel IS NULL) <> (question IS NULL)));

ALTER TABLE public.reel_post_table ADD CONSTRAINT reel_post_table_place_check CHECK ((place = ANY (ARRAY['instagram'::text, 'tiktok'::text, 'youtube'::text, 'facebook'::text, 'whatsapp'::text, 'x'::text])));

ALTER TABLE public.reel_post_table ADD CONSTRAINT reel_post_table_state_check CHECK ((state = ANY (ARRAY['line'::text, 'now'::text, 'sending'::text, 'posted'::text, 'failed'::text])));

ALTER TABLE public.reel_setting_table ADD CONSTRAINT reel_setting_table_one_check CHECK (one);

ALTER TABLE public.money_watch_table ADD CONSTRAINT money_watch_table_kind_check CHECK ((kind = ANY (ARRAY['balance'::text, 'payment'::text, 'withdraw'::text, 'books'::text, 'entry'::text, 'game'::text, 'job'::text, 'backup'::text])));

ALTER TABLE public.money_watch_run_table ADD CONSTRAINT money_watch_run_table_one_check CHECK (one);

ALTER TABLE public.backup_run_table ADD CONSTRAINT backup_run_table_bytes_check CHECK ((bytes > 0));

ALTER TABLE public.backup_run_table ADD CONSTRAINT backup_run_table_row_count_check CHECK ((row_count > 0));

ALTER TABLE public.notification_table ADD CONSTRAINT notification_table_kind_check CHECK ((kind = ANY (ARRAY['game_result'::text, 'game_cancelled'::text, 'top_up'::text, 'withdraw'::text, 'play_credit'::text, 'friend_request'::text, 'friend_accepted'::text, 'friend_joined'::text, 'tonight'::text, 'verified'::text, 'verify_no'::text, 'seal_off'::text, 'quiz_checked'::text, 'quiz_not_checked'::text, 'pin_reset'::text, 'team_answer'::text, 'desk_waiting'::text, 'games_open'::text, 'password_changed'::text, 'pin_changed'::text, 'grow'::text, 'money_watch'::text])));

ALTER TABLE public.balance_clear_table ADD CONSTRAINT balance_clear_table_why_check CHECK (((char_length(why) >= 3) AND (char_length(why) <= 200)));

ALTER TABLE public.daily_streaks_table ADD CONSTRAINT daily_streaks_table_2_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.payment_profile_table ADD CONSTRAINT payment_profile_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.reminder_table ADD CONSTRAINT reminder_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.statement_turn_table ADD CONSTRAINT statement_turn_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.topics_metrics_table ADD CONSTRAINT topic_metrics_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.help_agent_table ADD CONSTRAINT help_agent_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.help_agent_table ADD CONSTRAINT help_agent_table_added_by_fkey FOREIGN KEY (added_by) REFERENCES users_table(users_id) ON DELETE SET NULL;

ALTER TABLE public.payment_method_table ADD CONSTRAINT payment_method_table_payment_wallet_id_fkey FOREIGN KEY (payment_wallet_id) REFERENCES payment_wallet_table(payment_wallet_id) ON DELETE CASCADE;

ALTER TABLE public.redirect_consume_table ADD CONSTRAINT redirect_consume_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.advert_report_table ADD CONSTRAINT advert_report_table_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES advert_campaign_table(campaign_id) ON DELETE CASCADE;

ALTER TABLE public.topics_metrics_table ADD CONSTRAINT topic_metrics_table_topics_id_fkey FOREIGN KEY (topics_id) REFERENCES topics_table(topics_id) ON DELETE CASCADE;

ALTER TABLE public.pools_table ADD CONSTRAINT pools_table_challenge_id_fkey FOREIGN KEY (challenge_id) REFERENCES challenge_table(challenge_id) ON DELETE CASCADE;

ALTER TABLE public.option_tracker_table ADD CONSTRAINT option_tracker_table_options_id_fkey FOREIGN KEY (options_id) REFERENCES options_table(options_id) ON DELETE CASCADE;

ALTER TABLE public.questions_table ADD CONSTRAINT questions_table_topic_category_id_fkey FOREIGN KEY (topic_category_id) REFERENCES topic_category_table(topic_category_id) ON DELETE CASCADE;

ALTER TABLE public.personalized_table ADD CONSTRAINT personalized_table_topics_id_fkey FOREIGN KEY (topics_id) REFERENCES topics_table(topics_id) ON DELETE CASCADE;

ALTER TABLE public.transaction_table ADD CONSTRAINT transaction_table_payment_profile_receiver_id_fkey FOREIGN KEY (payment_profile_receiver_id) REFERENCES payment_profile_table(payment_profile_id) ON DELETE CASCADE;

ALTER TABLE public.gift_claim_table ADD CONSTRAINT gift_claim_table_gift_id_fkey FOREIGN KEY (gift_id) REFERENCES gift_code_table(gift_id) ON DELETE CASCADE;

ALTER TABLE public.help_status_table ADD CONSTRAINT help_status_table_said_by_fkey FOREIGN KEY (said_by) REFERENCES users_table(users_id) ON DELETE SET NULL;

ALTER TABLE public.achievements_progress_table ADD CONSTRAINT achievements_progress_table_redeem_code_id_fkey FOREIGN KEY (redeem_code_id) REFERENCES redeem_code_table(redeem_code_id) ON DELETE SET NULL;

ALTER TABLE public.redeemable_table ADD CONSTRAINT redeemable_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.question_tracker_table ADD CONSTRAINT question_tracker_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.grow_run_table ADD CONSTRAINT grow_run_table_play_fkey FOREIGN KEY (play) REFERENCES grow_play_table(play);

ALTER TABLE public.redeemable_table ADD CONSTRAINT redeemable_table_redeem_code_id_fkey FOREIGN KEY (redeem_code_id) REFERENCES redeem_code_table(redeem_code_id) ON DELETE CASCADE;

ALTER TABLE public.transaction_table ADD CONSTRAINT transaction_table_pools_id_fkey FOREIGN KEY (pools_id) REFERENCES pools_table(pools_id) ON DELETE CASCADE;

ALTER TABLE public.redeem_code_table ADD CONSTRAINT redeem_code_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.pools_question_table ADD CONSTRAINT pools_question_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.pools_question_table ADD CONSTRAINT pools_question_table_questions_id_fkey FOREIGN KEY (questions_id) REFERENCES questions_table(questions_id) ON DELETE CASCADE;

ALTER TABLE public.mission_progress_table ADD CONSTRAINT mission_progress_table_redeem_code_id_fkey FOREIGN KEY (redeem_code_id) REFERENCES redeem_code_table(redeem_code_id) ON DELETE CASCADE;

ALTER TABLE public.pools_question_table ADD CONSTRAINT pools_question_table_pools_id_fkey FOREIGN KEY (pools_id) REFERENCES pools_table(pools_id) ON DELETE CASCADE;

ALTER TABLE public.maker_count_table ADD CONSTRAINT maker_count_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.grow_told_table ADD CONSTRAINT grow_told_table_run_id_fkey FOREIGN KEY (run_id) REFERENCES grow_run_table(run_id) ON DELETE CASCADE;

ALTER TABLE public.challenge_table ADD CONSTRAINT challenge_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.first_game_table ADD CONSTRAINT first_game_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.user_engagement_progress_table ADD CONSTRAINT user_engagement_progress_table_pools_id_fkey FOREIGN KEY (pools_id) REFERENCES pools_table(pools_id) ON DELETE CASCADE;

ALTER TABLE public.feed_quiz_table ADD CONSTRAINT feed_quiz_table_share_quiz_id_fkey FOREIGN KEY (share_quiz_id) REFERENCES share_quiz_table(share_quiz_id) ON DELETE CASCADE;

ALTER TABLE public.feed_quiz_table ADD CONSTRAINT feed_quiz_table_feed_topic_fkey FOREIGN KEY (feed_topic) REFERENCES feed_topic_table(feed_topic);

ALTER TABLE public.questions_table ADD CONSTRAINT questions_table_question_type_id_fkey FOREIGN KEY (question_type_id) REFERENCES question_type_table(question_type_id) ON DELETE CASCADE;

ALTER TABLE public.feed_search_table ADD CONSTRAINT feed_search_table_share_quiz_id_fkey FOREIGN KEY (share_quiz_id) REFERENCES feed_quiz_table(share_quiz_id) ON DELETE CASCADE;

ALTER TABLE public.personalized_table ADD CONSTRAINT personalized_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.feed_seen_table ADD CONSTRAINT feed_seen_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.feed_seen_table ADD CONSTRAINT feed_seen_table_share_question_id_fkey FOREIGN KEY (share_question_id) REFERENCES share_question_table(share_question_id) ON DELETE CASCADE;

ALTER TABLE public.grow_told_table ADD CONSTRAINT grow_told_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.transaction_table ADD CONSTRAINT transaction_table_payment_profile_sender_id_fkey FOREIGN KEY (payment_profile_sender_id) REFERENCES payment_profile_table(payment_profile_id) ON DELETE CASCADE;

ALTER TABLE public.feed_taste_table ADD CONSTRAINT feed_taste_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.feed_taste_table ADD CONSTRAINT feed_taste_table_feed_topic_fkey FOREIGN KEY (feed_topic) REFERENCES feed_topic_table(feed_topic);

ALTER TABLE public.questions_table ADD CONSTRAINT questions_table_topics_id_fkey FOREIGN KEY (topics_id) REFERENCES topics_table(topics_id) ON DELETE CASCADE;

ALTER TABLE public.topics_table ADD CONSTRAINT topics_table_topic_category_id_fkey FOREIGN KEY (topic_category_id) REFERENCES topic_category_table(topic_category_id) ON DELETE CASCADE;

ALTER TABLE public.wallet_balance_table ADD CONSTRAINT wallet_balance_table_wallet_fkey FOREIGN KEY (payment_wallet_id) REFERENCES payment_wallet_table(payment_wallet_id);

ALTER TABLE public.feed_mark_table ADD CONSTRAINT feed_mark_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.feed_mark_table ADD CONSTRAINT feed_mark_table_share_quiz_id_fkey FOREIGN KEY (share_quiz_id) REFERENCES feed_quiz_table(share_quiz_id) ON DELETE CASCADE;

ALTER TABLE public.goal_done_table ADD CONSTRAINT goal_done_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.goal_done_table ADD CONSTRAINT goal_done_table_goal_key_fkey FOREIGN KEY (goal_key) REFERENCES goal_table(goal_key);

ALTER TABLE public.daily_streaks_table ADD CONSTRAINT daily_streaks_table_redeem_code_id_fkey FOREIGN KEY (redeem_code_id) REFERENCES redeem_code_table(redeem_code_id) ON DELETE CASCADE;

ALTER TABLE public.reports_table ADD CONSTRAINT reports_table_reports_user_involved_fkey FOREIGN KEY (reports_user_involved) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.payment_profile_table ADD CONSTRAINT payment_profile_table_payment_details_id_fkey FOREIGN KEY (payment_details_id) REFERENCES payment_details_table(payment_details_id) ON DELETE CASCADE;

ALTER TABLE public.share_question_table ADD CONSTRAINT share_question_table_share_quiz_id_fkey FOREIGN KEY (share_quiz_id) REFERENCES share_quiz_table(share_quiz_id) ON DELETE CASCADE;

ALTER TABLE public.verified_table ADD CONSTRAINT verified_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.notification_table ADD CONSTRAINT notification_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.question_correction_pay_table ADD CONSTRAINT question_correction_pay_table_correction_id_fkey FOREIGN KEY (correction_id) REFERENCES question_correction_table(correction_id);

ALTER TABLE public.share_option_table ADD CONSTRAINT share_option_table_share_question_id_fkey FOREIGN KEY (share_question_id) REFERENCES share_question_table(share_question_id) ON DELETE CASCADE;

ALTER TABLE public.question_correction_table ADD CONSTRAINT question_correction_table_questions_id_fkey FOREIGN KEY (questions_id) REFERENCES questions_table(questions_id);

ALTER TABLE public.answer_report_table ADD CONSTRAINT answer_report_table_questions_id_fkey FOREIGN KEY (questions_id) REFERENCES questions_table(questions_id);

ALTER TABLE public.questions_table ADD CONSTRAINT questions_table_question_time_id_fkey FOREIGN KEY (question_time_id) REFERENCES question_time_table(question_time_id) ON DELETE CASCADE;

ALTER TABLE public.staff_table ADD CONSTRAINT staff_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.option_tracker_table ADD CONSTRAINT option_tracker_table_question_tracker_id_fkey FOREIGN KEY (question_tracker_id) REFERENCES question_tracker_table(question_tracker_id) ON DELETE CASCADE;

ALTER TABLE public.users_table ADD CONSTRAINT users_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.invite_earning_table ADD CONSTRAINT invite_earning_table_pools_id_fkey FOREIGN KEY (pools_id) REFERENCES pools_table(pools_id);

ALTER TABLE public.verify_request_table ADD CONSTRAINT verify_request_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.scheduled_game_pool_table ADD CONSTRAINT scheduled_game_pool_table_game_date_fkey FOREIGN KEY (game_date) REFERENCES scheduled_game_table(game_date) ON DELETE CASCADE;

ALTER TABLE public.feed_quiz_table ADD CONSTRAINT feed_quiz_table_subject_fkey FOREIGN KEY (subject) REFERENCES subject_table(subject) ON DELETE SET NULL;

ALTER TABLE public.guardian_consent_table ADD CONSTRAINT guardian_consent_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.feed_subject_taste_table ADD CONSTRAINT feed_subject_taste_table_subject_fkey FOREIGN KEY (subject) REFERENCES subject_table(subject) ON DELETE CASCADE;

ALTER TABLE public.advert_view_table ADD CONSTRAINT advert_view_table_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES advert_campaign_table(campaign_id) ON DELETE CASCADE;

ALTER TABLE public.users_table ADD CONSTRAINT users_table_roles_id_fkey FOREIGN KEY (roles_id) REFERENCES roles_table(roles_id) ON DELETE RESTRICT;

ALTER TABLE public.invite_earning_table ADD CONSTRAINT invite_earning_table_inviter_fkey FOREIGN KEY (inviter) REFERENCES users_table(users_id);

ALTER TABLE public.topic_count_table ADD CONSTRAINT topic_count_table_topics_id_fkey FOREIGN KEY (topics_id) REFERENCES topics_table(topics_id) ON DELETE CASCADE;

ALTER TABLE public.feed_subject_taste_table ADD CONSTRAINT feed_subject_taste_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.session_devices ADD CONSTRAINT session_devices_session_id_fkey FOREIGN KEY (session_id) REFERENCES auth.sessions(id) ON DELETE CASCADE;

ALTER TABLE public.users_table ADD CONSTRAINT users_table_language_id_fkey FOREIGN KEY (language_id) REFERENCES language_table(language_id) ON DELETE RESTRICT;

ALTER TABLE public.share_comment_table ADD CONSTRAINT share_comment_table_share_comment_reply_to_fkey FOREIGN KEY (share_comment_reply_to) REFERENCES users_table(users_id) ON DELETE SET NULL;

ALTER TABLE public.share_comment_table ADD CONSTRAINT share_comment_table_share_comment_parent_fkey FOREIGN KEY (share_comment_parent) REFERENCES share_comment_table(share_comment_id) ON DELETE CASCADE;

ALTER TABLE public.hunt_code_table ADD CONSTRAINT hunt_code_table_hunt_id_fkey FOREIGN KEY (hunt_id) REFERENCES hunt_table(hunt_id) ON DELETE CASCADE;

ALTER TABLE public.content_translation_table ADD CONSTRAINT content_translation_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.staff_pass_table ADD CONSTRAINT staff_pass_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.share_answer_table ADD CONSTRAINT share_answer_table_share_option_id_fkey FOREIGN KEY (share_option_id) REFERENCES share_option_table(share_option_id) ON DELETE CASCADE;

ALTER TABLE public.share_comment_table ADD CONSTRAINT share_comment_table_share_quiz_id_fkey FOREIGN KEY (share_quiz_id) REFERENCES share_quiz_table(share_quiz_id) ON DELETE CASCADE;

ALTER TABLE public.share_comment_table ADD CONSTRAINT share_comment_table_share_comment_author_fkey FOREIGN KEY (share_comment_author) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.share_answer_table ADD CONSTRAINT share_answer_table_share_question_id_fkey FOREIGN KEY (share_question_id) REFERENCES share_question_table(share_question_id) ON DELETE CASCADE;

ALTER TABLE public.share_comment_report_table ADD CONSTRAINT share_comment_report_table_share_comment_id_fkey FOREIGN KEY (share_comment_id) REFERENCES share_comment_table(share_comment_id) ON DELETE CASCADE;

ALTER TABLE public.share_answer_table ADD CONSTRAINT share_answer_table_share_attempt_id_fkey FOREIGN KEY (share_attempt_id) REFERENCES share_attempt_table(share_attempt_id) ON DELETE CASCADE;

ALTER TABLE public.invite_earning_table ADD CONSTRAINT invite_earning_table_friend_fkey FOREIGN KEY (friend) REFERENCES users_table(users_id);

ALTER TABLE public.hunt_find_table ADD CONSTRAINT hunt_find_table_hunt_code_id_fkey FOREIGN KEY (hunt_code_id) REFERENCES hunt_code_table(hunt_code_id) ON DELETE CASCADE;

ALTER TABLE public.pools_members_table ADD CONSTRAINT pools_members_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.pools_members_table ADD CONSTRAINT pools_members_table_pools_id_fkey FOREIGN KEY (pools_id) REFERENCES pools_table(pools_id) ON DELETE CASCADE;

ALTER TABLE public.wallet_ledger_table ADD CONSTRAINT wallet_ledger_transaction_fkey FOREIGN KEY (transaction_id) REFERENCES transaction_table(transaction_id);

ALTER TABLE public.role_requests ADD CONSTRAINT role_requests_roles_id_fkey FOREIGN KEY (roles_id) REFERENCES roles_table(roles_id);

ALTER TABLE public.friend_table ADD CONSTRAINT friend_table_friend_low_fkey FOREIGN KEY (friend_low) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.friend_table ADD CONSTRAINT friend_table_friend_high_fkey FOREIGN KEY (friend_high) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.friend_table ADD CONSTRAINT friend_table_friend_requested_by_fkey FOREIGN KEY (friend_requested_by) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.share_attempt_table ADD CONSTRAINT share_attempt_table_share_quiz_id_fkey FOREIGN KEY (share_quiz_id) REFERENCES share_quiz_table(share_quiz_id) ON DELETE CASCADE;

ALTER TABLE public.wallet_ledger_table ADD CONSTRAINT wallet_ledger_payment_wallet_fkey FOREIGN KEY (payment_wallet_id) REFERENCES payment_wallet_table(payment_wallet_id);

ALTER TABLE public.role_grants ADD CONSTRAINT role_grants_roles_id_to_fkey FOREIGN KEY (roles_id_to) REFERENCES roles_table(roles_id);

ALTER TABLE public.play_credit_hold_table ADD CONSTRAINT play_credit_hold_table_source_code_id_fkey FOREIGN KEY (source_code_id) REFERENCES redeem_code_table(redeem_code_id);

ALTER TABLE public.play_credit_hold_table ADD CONSTRAINT play_credit_hold_table_entry_code_id_fkey FOREIGN KEY (entry_code_id) REFERENCES redeem_code_table(redeem_code_id);

ALTER TABLE public.users_table ADD CONSTRAINT users_table_country_id_fkey FOREIGN KEY (country_id) REFERENCES country_table(country_id) ON DELETE RESTRICT;

ALTER TABLE public.giveback_table ADD CONSTRAINT giveback_redeem_code_rule_fkey FOREIGN KEY (redeem_code_rule_id) REFERENCES redeem_code_rule_table(redeem_code_rule_id) ON DELETE SET NULL;

ALTER TABLE public.question_draft_log_table ADD CONSTRAINT question_draft_log_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.content_translator_table ADD CONSTRAINT content_translator_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.users_settings_table ADD CONSTRAINT users_settings_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.role_requirements ADD CONSTRAINT role_requirements_roles_id_fkey FOREIGN KEY (roles_id) REFERENCES roles_table(roles_id) ON DELETE CASCADE;

ALTER TABLE public.open_wait_table ADD CONSTRAINT open_wait_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.users_table ADD CONSTRAINT users_table_translation_language_id_fkey FOREIGN KEY (translation_language_id) REFERENCES language_table(language_id);

ALTER TABLE public.redeem_code_table ADD CONSTRAINT redeem_code_table_giveback_id_fkey FOREIGN KEY (giveback_id) REFERENCES giveback_table(giveback_id) ON DELETE SET NULL;

ALTER TABLE public.invite_bonus_table ADD CONSTRAINT invite_bonus_table_friend_fkey FOREIGN KEY (friend) REFERENCES users_table(users_id);

ALTER TABLE public.invite_bonus_table ADD CONSTRAINT invite_bonus_table_beneficiary_fkey FOREIGN KEY (beneficiary) REFERENCES users_table(users_id);

ALTER TABLE public.grow_open_table ADD CONSTRAINT grow_open_table_slug_fkey FOREIGN KEY (slug) REFERENCES grow_link_table(slug) ON DELETE CASCADE;

ALTER TABLE public.suspicious_activities ADD CONSTRAINT suspicious_activities_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES users_table(users_id) ON DELETE SET NULL;

ALTER TABLE public.suspicious_activities ADD CONSTRAINT suspicious_activities_user_id_fkey FOREIGN KEY (user_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.fraud_logs ADD CONSTRAINT fraud_logs_pool_id_fkey FOREIGN KEY (pool_id) REFERENCES pools_table(pools_id) ON DELETE SET NULL;

ALTER TABLE public.share_group_member_table ADD CONSTRAINT share_group_member_table_share_group_id_fkey FOREIGN KEY (share_group_id) REFERENCES share_group_table(share_group_id);

ALTER TABLE public.share_quiz_table ADD CONSTRAINT share_quiz_table_share_group_id_fkey FOREIGN KEY (share_group_id) REFERENCES share_group_table(share_group_id);

ALTER TABLE public.fraud_logs ADD CONSTRAINT fraud_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.reports_table ADD CONSTRAINT reports_table_reports_by_fkey FOREIGN KEY (reports_by) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.flutterwave_customer_table ADD CONSTRAINT flutterwave_customer_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.mission_table ADD CONSTRAINT mission_table_reward_id_fkey FOREIGN KEY (reward_id) REFERENCES reward_table(reward_id) ON DELETE CASCADE;

ALTER TABLE public.users_followers_table ADD CONSTRAINT users_followers_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.pools_members_table ADD CONSTRAINT pools_members_table_transaction_id_fkey FOREIGN KEY (transaction_id) REFERENCES transaction_table(transaction_id) ON DELETE CASCADE;

ALTER TABLE public.contributor_earning_table ADD CONSTRAINT contributor_earning_table_pools_id_fkey FOREIGN KEY (pools_id) REFERENCES pools_table(pools_id);

ALTER TABLE public.contributor_earning_table ADD CONSTRAINT contributor_earning_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id);

ALTER TABLE public.picture_desk_table ADD CONSTRAINT picture_desk_table_set_by_fkey FOREIGN KEY (set_by) REFERENCES users_table(users_id);

ALTER TABLE public.grow_from_table ADD CONSTRAINT grow_from_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.grow_from_table ADD CONSTRAINT grow_from_table_slug_fkey FOREIGN KEY (slug) REFERENCES grow_link_table(slug) ON DELETE CASCADE;

ALTER TABLE public.media_operation_table ADD CONSTRAINT media_operation_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.reel_post_table ADD CONSTRAINT reel_post_table_reel_fkey FOREIGN KEY (reel) REFERENCES reel_table(reel) ON DELETE CASCADE;

ALTER TABLE public.pools_table ADD CONSTRAINT pools_table_topics_id_fkey FOREIGN KEY (topics_id) REFERENCES topics_table(topics_id) ON DELETE CASCADE;

ALTER TABLE public.achievements_table ADD CONSTRAINT achievements_table_reward_id_fkey FOREIGN KEY (reward_id) REFERENCES reward_table(reward_id) ON DELETE CASCADE;

ALTER TABLE public.share_reward_table ADD CONSTRAINT share_reward_table_share_quiz_id_fkey FOREIGN KEY (share_quiz_id) REFERENCES share_quiz_table(share_quiz_id);

ALTER TABLE public.users_followers_table ADD CONSTRAINT users_followers_table_users_creator_id_fkey FOREIGN KEY (users_creator_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.payment_wallet_table ADD CONSTRAINT payment_wallet_table_country_id_fkey FOREIGN KEY (country_id) REFERENCES country_table(country_id) ON DELETE SET NULL;

ALTER TABLE public.share_reward_winner_table ADD CONSTRAINT share_reward_winner_table_share_quiz_id_fkey FOREIGN KEY (share_quiz_id) REFERENCES share_reward_table(share_quiz_id);

ALTER TABLE public.users_table ADD CONSTRAINT users_table_transaction_id_fkey FOREIGN KEY (transaction_id) REFERENCES transaction_table(transaction_id) ON DELETE SET NULL;

ALTER TABLE public.pools_question_serve_table ADD CONSTRAINT pools_question_serve_table_pools_question_id_fkey FOREIGN KEY (pools_question_id) REFERENCES pools_question_table(pools_question_id) ON DELETE CASCADE;

ALTER TABLE public.achievements_progress_table ADD CONSTRAINT achievements_progress_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.mission_progress_table ADD CONSTRAINT mission_progress_table_mission_id_fkey FOREIGN KEY (mission_id) REFERENCES mission_table(mission_id) ON DELETE CASCADE;

ALTER TABLE public.share_quiz_table ADD CONSTRAINT share_quiz_table_share_quiz_owner_fkey FOREIGN KEY (share_quiz_owner) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.tell_us_table ADD CONSTRAINT tell_us_table_taken_by_fkey FOREIGN KEY (taken_by) REFERENCES users_table(users_id) ON DELETE SET NULL;

ALTER TABLE public.mission_progress_table ADD CONSTRAINT mission_progress_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.wallet_ledger_table ADD CONSTRAINT wallet_ledger_pools_fkey FOREIGN KEY (pools_id) REFERENCES pools_table(pools_id) ON DELETE SET NULL;

ALTER TABLE public.users_table ADD CONSTRAINT users_table_users_referred_id_fkey FOREIGN KEY (users_referred_id) REFERENCES users_table(users_id) ON DELETE SET NULL;

ALTER TABLE public.wallet_ledger_table ADD CONSTRAINT wallet_ledger_table_redeem_code_id_fkey FOREIGN KEY (redeem_code_id) REFERENCES redeem_code_table(redeem_code_id) ON DELETE SET NULL;

ALTER TABLE public.practice_answer_table ADD CONSTRAINT practice_answer_table_practice_round_id_fkey FOREIGN KEY (practice_round_id) REFERENCES practice_round_table(practice_round_id) ON DELETE CASCADE;

ALTER TABLE public.options_table ADD CONSTRAINT options_table_questions_id_fkey FOREIGN KEY (questions_id) REFERENCES questions_table(questions_id) ON DELETE CASCADE;

ALTER TABLE public.topic_settings_table ADD CONSTRAINT topic_settings_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.question_tracker_table ADD CONSTRAINT question_tracker_table_pools_question_id_fkey FOREIGN KEY (pools_question_id) REFERENCES pools_question_table(pools_question_id) ON DELETE CASCADE;

ALTER TABLE public.question_bank_draft_table ADD CONSTRAINT question_bank_draft_table_bank_topic_id_fkey FOREIGN KEY (bank_topic_id) REFERENCES question_bank_topic_table(bank_topic_id) ON DELETE CASCADE;

ALTER TABLE public.redirect_consume_table ADD CONSTRAINT redirect_consume_table_redirect_link_id_fkey FOREIGN KEY (redirect_link_id) REFERENCES redirect_link_table(redirect_link_id) ON DELETE CASCADE;

ALTER TABLE public.redeem_code_table ADD CONSTRAINT redeem_code_table_redeem_code_rule_id_fkey FOREIGN KEY (redeem_code_rule_id) REFERENCES redeem_code_rule_table(redeem_code_rule_id) ON DELETE CASCADE;

ALTER TABLE public.push_device_table ADD CONSTRAINT push_device_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.pools_members_table ADD CONSTRAINT pools_members_table_redeemable_id_fkey FOREIGN KEY (redeemable_id) REFERENCES redeemable_table(redeemable_id) ON DELETE CASCADE;

ALTER TABLE public.challenge_table ADD CONSTRAINT challenge_table_game_mode_id_fkey FOREIGN KEY (game_mode_id) REFERENCES game_mode_table(game_mode_id) ON DELETE CASCADE;

ALTER TABLE public.achievements_progress_table ADD CONSTRAINT achievements_progress_table_achievements_id_fkey FOREIGN KEY (achievements_id) REFERENCES achievements_table(achievements_id) ON DELETE CASCADE;

ALTER TABLE public.user_engagement_progress_table ADD CONSTRAINT user_engagement_progress_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE public.topic_settings_table ADD CONSTRAINT topic_settings_table_topics_id_fkey FOREIGN KEY (topics_id) REFERENCES topics_table(topics_id) ON DELETE CASCADE;

ALTER TABLE public.topic_settings_table ADD CONSTRAINT topic_settings_table_topic_category_id_fkey FOREIGN KEY (topic_category_id) REFERENCES topic_category_table(topic_category_id) ON DELETE CASCADE;

ALTER TABLE public.tell_us_line_table ADD CONSTRAINT tell_us_line_table_tell_id_fkey FOREIGN KEY (tell_id) REFERENCES tell_us_table(tell_id) ON DELETE CASCADE;

ALTER TABLE public.tell_us_line_table ADD CONSTRAINT tell_us_line_table_written_by_fkey FOREIGN KEY (written_by) REFERENCES users_table(users_id) ON DELETE SET NULL;

ALTER TABLE public.payment_profile_table ADD CONSTRAINT payment_profile_table_payment_method_id_fkey FOREIGN KEY (payment_method_id) REFERENCES payment_method_table(payment_method_id) ON DELETE CASCADE;

-- ============================================================
-- INDEXES
-- ============================================================

CREATE INDEX ad_account_ledger_user_idx ON public.ad_account_ledger_table USING btree (users_id, created_at DESC);

CREATE INDEX advert_campaign_owner_idx ON public.advert_campaign_table USING btree (owner_id, created_at DESC);

CREATE INDEX advert_campaign_review_idx ON public.advert_campaign_table USING btree (review_status) WHERE (review_status = 'waiting'::text);

CREATE INDEX advert_view_campaign_idx ON public.advert_view_table USING btree (campaign_id, shown_at DESC);

CREATE INDEX advert_view_user_idx ON public.advert_view_table USING btree (users_id, shown_at DESC);

CREATE INDEX answer_report_open_idx ON public.answer_report_table USING btree (questions_id, created_at) WHERE (report_status = 'open'::text);

CREATE INDEX answer_report_user_idx ON public.answer_report_table USING btree (users_id, created_at);

CREATE INDEX contributor_earning_pool_idx ON public.contributor_earning_table USING btree (pools_id, users_id);

CREATE INDEX contributor_earning_user_idx ON public.contributor_earning_table USING btree (users_id, created DESC);

CREATE INDEX credit_treasury_ledger_time ON public.credit_treasury_ledger_table USING btree (created_at DESC);

CREATE INDEX feed_mark_quiz_idx ON public.feed_mark_table USING btree (share_quiz_id, kind);

CREATE INDEX feed_mark_recent_idx ON public.feed_mark_table USING btree (created_at DESC) WHERE (kind = ANY (ARRAY['like'::text, 'share'::text, 'play'::text]));

CREATE INDEX feed_quiz_asked_idx ON public.feed_quiz_table USING btree (ask_at) WHERE ((ask_at IS NOT NULL) AND (ask_no_at IS NULL) AND (checked_at IS NULL) AND (hidden_at IS NULL));

CREATE INDEX feed_quiz_best_idx ON public.feed_quiz_table USING btree (locale, quality DESC) WHERE (hidden_at IS NULL);

CREATE INDEX feed_quiz_maker_idx ON public.feed_quiz_table USING btree (maker, published_at DESC);

CREATE INDEX feed_quiz_new_idx ON public.feed_quiz_table USING btree (locale, published_at DESC) WHERE (hidden_at IS NULL);

CREATE INDEX feed_quiz_scene_idx ON public.feed_quiz_table USING btree (scene, published_at DESC);

CREATE INDEX feed_quiz_subject_idx ON public.feed_quiz_table USING btree (locale, subject, quality DESC) WHERE ((hidden_at IS NULL) AND (subject IS NOT NULL));

CREATE INDEX feed_quiz_topic_idx ON public.feed_quiz_table USING btree (locale, feed_topic, quality DESC) WHERE (hidden_at IS NULL);

CREATE INDEX feed_search_idx ON public.feed_search_table USING gin (search_text gin_trgm_ops);

CREATE INDEX feed_seen_recent_idx ON public.feed_seen_table USING btree (users_id, seen_at DESC);

CREATE INDEX first_game_claimed_idx ON public.first_game_table USING btree (claimed_at);

CREATE INDEX first_game_phone_idx ON public.first_game_table USING btree (phone);

CREATE INDEX friend_high_idx ON public.friend_table USING btree (friend_high);

CREATE INDEX geo_blocklist_geo_btree ON public.geo_blocklist USING btree (block_type, country_code, state_code);

CREATE INDEX geo_blocklist_ip_gist ON public.geo_blocklist USING gist (cidr_range inet_ops) WHERE (block_type = 'ip'::text);

CREATE INDEX gift_code_sponsor_idx ON public.gift_code_table USING btree (sponsor_id, created_at DESC);

CREATE INDEX grow_from_table_slug ON public.grow_from_table USING btree (slug);

CREATE INDEX grow_run_table_sent ON public.grow_run_table USING btree (play, decided_at) WHERE (state = 'sent'::text);

CREATE INDEX grow_told_table_person ON public.grow_told_table USING btree (users_id);

CREATE INDEX guardian_consent_user_idx ON public.guardian_consent_table USING btree (users_id, requested_at DESC);

CREATE INDEX help_agent_added_idx ON public.help_agent_table USING btree (added_by);

CREATE INDEX help_look_who_idx ON public.help_look_table USING btree (users_id, looked_at DESC);

CREATE INDEX help_status_by_idx ON public.help_status_table USING btree (said_by);

CREATE INDEX hunt_find_user_idx ON public.hunt_find_table USING btree (users_id);

CREATE INDEX hunt_guess_user_idx ON public.hunt_guess_table USING btree (users_id, guessed_at DESC);

CREATE INDEX idx_category_group_table_id ON public._unused_category_group_table USING btree (category_group_id);

CREATE INDEX idx_challenge_question_count ON public.challenge_table USING btree (challenge_question_count);

CREATE INDEX idx_followers_creator_id ON public.users_followers_table USING btree (users_creator_id);

CREATE INDEX idx_followers_user_id ON public.users_followers_table USING btree (users_id);

CREATE INDEX idx_followers_users_id ON public.users_followers_table USING btree (users_id) INCLUDE (users_creator_id);

CREATE INDEX idx_fraud_logs_action ON public.fraud_logs USING btree (action);

CREATE INDEX idx_fraud_logs_created_at ON public.fraud_logs USING btree (created_at DESC);

CREATE INDEX idx_fraud_logs_device_fingerprint ON public.fraud_logs USING btree (device_fingerprint);

CREATE INDEX idx_fraud_logs_ip_address ON public.fraud_logs USING btree (ip_address);

CREATE INDEX idx_fraud_logs_pool_id ON public.fraud_logs USING btree (pool_id);

CREATE INDEX idx_fraud_logs_user_id ON public.fraud_logs USING btree (user_id);

CREATE INDEX idx_giveback_code ON public.giveback_table USING btree (giveback_code);

CREATE INDEX idx_giveback_sort ON public.giveback_table USING btree (sort_created_id DESC);

CREATE INDEX idx_newsletter_email ON public.newsletter_table USING btree (newsletter_email);

CREATE INDEX idx_options_table_question_id ON public.options_table USING btree (questions_id);

CREATE INDEX idx_payment_profile_users_id ON public.payment_profile_table USING btree (users_id);

CREATE INDEX idx_personalized_users_id ON public.personalized_table USING btree (users_id) INCLUDE (topics_id);

CREATE INDEX idx_pools_code ON public.pools_table USING btree (pools_code) WHERE ((pools_status = 'Pools.open'::text) AND (pools_visible = true));

CREATE INDEX idx_pools_id_status_locale ON public.pools_table USING btree (pools_id, pools_status, pools_locale) WHERE (pools_status = ANY (ARRAY['Pools.active'::text, 'Pools.open'::text]));

CREATE INDEX idx_pools_members_pool_user ON public.pools_members_table USING btree (pools_id, users_id);

CREATE INDEX idx_pools_members_user_id ON public.pools_members_table USING btree (users_id) INCLUDE (pools_id);

CREATE INDEX idx_pools_members_user_pool ON public.pools_members_table USING btree (users_id, pools_id);

CREATE INDEX idx_pools_members_users_id ON public.pools_members_table USING btree (users_id);

CREATE INDEX idx_pools_question_pool_id ON public.pools_question_table USING btree (pools_id) INCLUDE (pools_question_id);

CREATE INDEX idx_pools_question_questions_id ON public.pools_question_table USING btree (questions_id) INCLUDE (pools_question_id);

CREATE INDEX idx_pools_sort_created_desc ON public.pools_table USING btree (sort_created_id DESC);

CREATE INDEX idx_pools_status_visible_starting ON public.pools_table USING btree (pools_status, pools_visible, pools_starting_at) WHERE ((pools_starting_at IS NULL) AND (pools_visible = true));

CREATE INDEX idx_pools_table_id_code ON public.pools_table USING btree (pools_id, pools_code);

CREATE INDEX idx_pools_table_status_job ON public.pools_table USING btree (pools_status, pools_job);

CREATE INDEX idx_pools_table_status_topics ON public.pools_table USING btree (pools_status, topics_id);

CREATE INDEX idx_pools_topic_status ON public.pools_table USING btree (topics_id, pools_status);

CREATE INDEX idx_questions_table_id ON public.questions_table USING btree (questions_id);

CREATE INDEX idx_questions_table_topic ON public.questions_table USING btree (topics_id);

CREATE INDEX idx_questions_topic_visible ON public.questions_table USING btree (topics_id, questions_visible);

CREATE INDEX idx_question_tracker_user_pool_question ON public.question_tracker_table USING btree (users_id, pools_question_id);

CREATE INDEX idx_question_tracker_user_status ON public.question_tracker_table USING btree (users_id, question_tracker_question_status) INCLUDE (pools_question_id);

CREATE INDEX idx_redeem_code_giveback ON public.redeem_code_table USING btree (giveback_id) WHERE (giveback_id IS NOT NULL);

CREATE INDEX idx_suspicious_activities_created_at ON public.suspicious_activities USING btree (created_at DESC);

CREATE INDEX idx_suspicious_activities_severity ON public.suspicious_activities USING btree (severity);

CREATE INDEX idx_suspicious_activities_status ON public.suspicious_activities USING btree (status);

CREATE INDEX idx_suspicious_activities_user_id ON public.suspicious_activities USING btree (user_id);

CREATE INDEX idx_topic_category_table_id ON public.topic_category_table USING btree (topic_category_id);

CREATE INDEX idx_topic_category_table_sort ON public.topic_category_table USING btree (sort_created_id);

CREATE INDEX idx_topics_id ON public.topics_table USING btree (topics_id);

CREATE INDEX idx_topics_sort_updated_desc ON public.topics_table USING btree (sort_updated_id DESC);

CREATE INDEX idx_topics_sort_updated ON public.topics_table USING btree (sort_updated_id DESC);

CREATE INDEX idx_topics_table_id ON public.topics_table USING btree (topics_id);

CREATE INDEX idx_transaction_ledger_reconcile ON public.transaction_table USING btree (transaction_updated_at) WHERE (transaction_ledger_status = ANY (ARRAY['pending'::text, 'failed'::text]));

CREATE INDEX idx_transaction_receiver_profile ON public.transaction_table USING btree (payment_profile_receiver_id, sort_created_id DESC);

CREATE INDEX idx_transaction_sender_profile ON public.transaction_table USING btree (payment_profile_sender_id, sort_created_id DESC);

CREATE INDEX idx_transaction_sort_created ON public.transaction_table USING btree (sort_created_id DESC);

CREATE INDEX idx_wallet_balance_currency ON public.wallet_balance_table USING btree (currency);

CREATE INDEX idx_wallet_ledger_currency_date ON public.wallet_ledger_table USING btree (currency, sort_created_id DESC);

CREATE INDEX idx_wallet_ledger_pools ON public.wallet_ledger_table USING btree (pools_id) WHERE (pools_id IS NOT NULL);

CREATE INDEX idx_wallet_ledger_reconciled ON public.wallet_ledger_table USING btree (reconciled_at) WHERE (reconciled_at IS NOT NULL);

CREATE INDEX idx_wallet_ledger_redeem_code ON public.wallet_ledger_table USING btree (redeem_code_id) WHERE (redeem_code_id IS NOT NULL);

CREATE INDEX idx_wallet_ledger_transaction ON public.wallet_ledger_table USING btree (transaction_id) WHERE (transaction_id IS NOT NULL);

CREATE INDEX idx_wallet_ledger_treasury_type ON public.wallet_ledger_table USING btree (transaction_type, sort_created_id DESC) WHERE (transaction_type = ANY (ARRAY['TransactionType.quiz'::text, 'TransactionType.participation'::text, 'TransactionType.adc_cashout'::text, 'TransactionType.adc_add_from_fiat'::text]));

CREATE INDEX idx_wallet_ledger_wallet_created ON public.wallet_ledger_table USING btree (payment_wallet_id, sort_created_id DESC);

CREATE INDEX income_ledger_time ON public.income_ledger_table USING btree (created_at DESC);

CREATE INDEX invite_bonus_beneficiary_idx ON public.invite_bonus_table USING btree (beneficiary);

CREATE INDEX invite_earning_inviter_idx ON public.invite_earning_table USING btree (inviter, created DESC);

CREATE INDEX ip_geo_cache_pending ON public.ip_geo_cache USING btree (status) WHERE (status = 'pending'::text);

CREATE INDEX label_ticket_question_idx ON public.label_ticket_table USING btree (questions_id) WHERE ((NOT gold) AND (answer IS NOT NULL));

CREATE INDEX label_ticket_user_idx ON public.label_ticket_table USING btree (users_id, issued_at DESC);

CREATE INDEX money_watch_table_open ON public.money_watch_table USING btree (first_at) WHERE ((ended_at IS NULL) AND (known_at IS NULL));

CREATE INDEX notification_table_age ON public.notification_table USING btree (created_at);

CREATE INDEX notification_table_newest ON public.notification_table USING btree (users_id, created_at DESC, notification_id DESC);

CREATE INDEX notification_table_unread ON public.notification_table USING btree (users_id) WHERE (read_at IS NULL);

CREATE INDEX option_tracker_by_question ON public.option_tracker_table USING btree (question_tracker_id);

CREATE INDEX picture_desk_by_idx ON public.picture_desk_table USING btree (set_by);

CREATE INDEX picture_desk_newest_idx ON public.picture_desk_table USING btree (kind, key, choice_id DESC);

CREATE INDEX play_credit_hold_entry_idx ON public.play_credit_hold_table USING btree (entry_code_id);

CREATE INDEX play_credit_hold_source_idx ON public.play_credit_hold_table USING btree (source_code_id);

CREATE INDEX practice_round_user_idx ON public.practice_round_table USING btree (users_id, started_at DESC);

CREATE INDEX prize_hold_open_idx ON public.prize_hold_table USING btree (created_at) WHERE (hold_status = 'held'::text);

CREATE INDEX push_device_table_user ON public.push_device_table USING btree (users_id);

CREATE INDEX question_bank_draft_queue ON public.question_bank_draft_table USING btree (bank_topic_id, bank_draft_passed, bank_draft_sample, bank_draft_review);

CREATE INDEX question_draft_log_user_idx ON public.question_draft_log_table USING btree (users_id, created_at DESC);

CREATE INDEX questions_created_by_gin ON public.questions_table USING gin (questions_created_by);

CREATE INDEX questions_reviewed_by_gin ON public.questions_table USING gin (questions_reviewed_by);

CREATE INDEX questions_table_question_type_id_idx ON public.questions_table USING btree (question_type_id);

CREATE INDEX questions_table_topic_category_id_idx ON public.questions_table USING btree (topic_category_id);

CREATE INDEX questions_visibility_approval_idx ON public.questions_table USING btree (visibility, approval_status, topics_id);

CREATE INDEX redeem_code_kept_idx ON public.redeem_code_table USING btree (users_id) WHERE (redeem_code_kept IS NOT NULL);

CREATE INDEX reel_post_table_line ON public.reel_post_table USING btree (asked_at) WHERE (state = ANY (ARRAY['line'::text, 'now'::text, 'sending'::text]));

CREATE INDEX reminder_table_tonight ON public.reminder_table USING btree (users_id) WHERE tonight;

CREATE INDEX role_grants_users_id_role_grants_created_at_idx ON public.role_grants USING btree (users_id, role_grants_created_at DESC);

CREATE INDEX security_audit_log_time_idx ON public.security_audit_log USING btree (occurred_at DESC);

CREATE INDEX security_audit_log_type_time_idx ON public.security_audit_log USING btree (event_type, occurred_at DESC);

CREATE INDEX security_audit_log_user_time_idx ON public.security_audit_log USING btree (users_id, occurred_at DESC);

CREATE INDEX session_devices_user_id_idx ON public.session_devices USING btree (user_id);

CREATE INDEX session_locks_user_idx ON public.session_locks USING btree (user_id);

CREATE INDEX share_attempt_board_idx ON public.share_attempt_table USING btree (share_quiz_id, share_attempt_correct DESC, share_attempt_ms, share_attempt_done) WHERE (share_attempt_done IS NOT NULL);

CREATE INDEX share_attempt_done_idx ON public.share_attempt_table USING btree (share_attempt_done) WHERE (share_attempt_done IS NOT NULL);

CREATE INDEX share_attempt_player_done_idx ON public.share_attempt_table USING btree (share_attempt_player, share_attempt_done);

CREATE INDEX share_attempt_player_idx ON public.share_attempt_table USING btree (share_attempt_player);

CREATE INDEX share_attempt_started_idx ON public.share_attempt_table USING btree (share_attempt_started);

CREATE INDEX share_claim_guest_idx ON public.share_claim_table USING btree (share_claim_guest);

CREATE INDEX share_comment_author_idx ON public.share_comment_table USING btree (share_comment_author, share_comment_created DESC);

CREATE INDEX share_comment_parent_idx ON public.share_comment_table USING btree (share_comment_parent, share_comment_created, share_comment_id) WHERE (share_comment_parent IS NOT NULL);

CREATE INDEX share_comment_quiz_idx ON public.share_comment_table USING btree (share_quiz_id, share_comment_created DESC, share_comment_id DESC);

CREATE INDEX share_group_member_user_idx ON public.share_group_member_table USING btree (users_id);

CREATE INDEX share_quiz_group_idx ON public.share_quiz_table USING btree (share_group_id) WHERE (share_group_id IS NOT NULL);

CREATE INDEX share_quiz_owner_idx ON public.share_quiz_table USING btree (share_quiz_owner, share_quiz_created_at DESC);

CREATE INDEX sign_in_try_place_idx ON public.sign_in_try_table USING btree (place, at);

CREATE INDEX sign_in_try_who_idx ON public.sign_in_try_table USING btree (who, at);

CREATE INDEX sign_up_ticket_place_idx ON public.sign_up_ticket_table USING btree (place, made_at);

CREATE INDEX statement_turn_person_idx ON public.statement_turn_table USING btree (users_id, asked_at DESC);

CREATE INDEX tell_us_line_by_idx ON public.tell_us_line_table USING btree (written_by, created_at);

CREATE INDEX tell_us_line_idx ON public.tell_us_line_table USING btree (tell_id, line_id);

CREATE INDEX tell_us_mark_idx ON public.tell_us_table USING btree (mark) WHERE (mark IS NOT NULL);

CREATE INDEX tell_us_mine_idx ON public.tell_us_table USING btree (users_id, last_at DESC, tell_id DESC);

CREATE INDEX tell_us_new_idx ON public.tell_us_table USING btree (created_at);

CREATE INDEX tell_us_open_idx ON public.tell_us_table USING btree (waits_at, tell_id) WHERE (state = 'open'::text);

CREATE INDEX tell_us_state_idx ON public.tell_us_table USING btree (state, last_at DESC, tell_id DESC);

CREATE INDEX tell_us_taken_idx ON public.tell_us_table USING btree (taken_by, last_at DESC, tell_id DESC);

CREATE INDEX topic_category_visibility_approval_idx ON public.topic_category_table USING btree (visibility, approval_status);

CREATE INDEX topic_count_games ON public.topic_count_table USING btree (games DESC, topics_id);

CREATE INDEX topics_table_topic_category_id_idx ON public.topics_table USING btree (topic_category_id);

CREATE INDEX topics_visibility_approval_idx ON public.topics_table USING btree (visibility, approval_status, topic_category_id);

CREATE INDEX translation_mine ON public.content_translation_table USING btree (users_id, state, taken_at DESC);

CREATE INDEX translation_queue ON public.content_translation_table USING btree (into_code, sent_at) WHERE (state = 'waiting'::text);

CREATE INDEX translation_topic ON public.content_translation_table USING btree (topics_id) WHERE (kind = 'question'::text);

CREATE INDEX users_referred_idx ON public.users_table USING btree (users_referred_id) WHERE (users_referred_id IS NOT NULL);

CREATE INDEX users_table_users_email_idx ON public.users_table USING btree (users_email);

CREATE INDEX users_table_users_phone_idx ON public.users_table USING btree (users_phone);

CREATE INDEX verify_request_person ON public.verify_request_table USING btree (users_id, created_at DESC);

CREATE INDEX verify_request_queue ON public.verify_request_table USING btree (created_at) WHERE (status = 'waiting'::text);

CREATE UNIQUE INDEX challenge_key_idx ON public.challenge_table USING btree (challenge_key) WHERE (users_id IS NULL);

CREATE UNIQUE INDEX giveback_table_sort_created_id_key ON public.giveback_table USING btree (sort_created_id);

CREATE UNIQUE INDEX grow_run_table_one ON public.grow_run_table USING btree (play) WHERE (state = 'waiting'::text);

CREATE UNIQUE INDEX idx_unique_open_pool_per_topic_challenge_in_locale ON public.pools_table USING btree (topics_id, challenge_id, pools_locale) WHERE ((pools_status = 'Pools.open'::text) AND (pools_starting_at IS NULL));

CREATE UNIQUE INDEX question_bank_draft_unique_q ON public.question_bank_draft_table USING btree (bank_topic_id, lower(bank_draft_question));

CREATE UNIQUE INDEX reel_post_table_once ON public.reel_post_table USING btree (reel, place) WHERE (state <> 'failed'::text);

CREATE UNIQUE INDEX reel_post_table_question ON public.reel_post_table USING btree (question, place);

CREATE UNIQUE INDEX role_requests_users_id_idx ON public.role_requests USING btree (users_id) WHERE (role_requests_status = 'RoleRequest.pending'::text);

CREATE UNIQUE INDEX share_reward_winner_attempt_idx ON public.share_reward_winner_table USING btree (share_attempt_id);

CREATE UNIQUE INDEX transaction_idempotency_key_uidx ON public.transaction_table USING btree (transaction_idempotency_key) WHERE (transaction_idempotency_key IS NOT NULL);

CREATE UNIQUE INDEX translation_one_live ON public.content_translation_table USING btree (kind, content_id, into_code) WHERE (state = ANY (ARRAY['taken'::text, 'waiting'::text, 'approved'::text]));

CREATE UNIQUE INDEX users_table_username_lower_key ON public.users_table USING btree (lower(users_username));

CREATE UNIQUE INDEX verify_request_one_waiting ON public.verify_request_table USING btree (users_id) WHERE (status = 'waiting'::text);

-- ============================================================
-- VIEWS
-- ============================================================

CREATE OR REPLACE VIEW public.fraud_analytics AS
 SELECT fraud_logs.user_id,
    count(*) AS total_checks,
    avg(fraud_logs.risk_score) AS avg_risk_score,
    max(fraud_logs.risk_score) AS max_risk_score,
    count(
        CASE
            WHEN (fraud_logs.allowed = false) THEN 1
            ELSE NULL::integer
        END) AS blocked_count,
    count(DISTINCT fraud_logs.device_fingerprint) AS unique_devices,
    count(DISTINCT fraud_logs.ip_address) AS unique_ips,
    max(fraud_logs.created_at) AS last_check
   FROM fraud_logs
  GROUP BY fraud_logs.user_id;

-- ============================================================
-- TRIGGERS
-- ============================================================

CREATE TRIGGER ad_account_ledger_append_only BEFORE DELETE OR UPDATE ON public.ad_account_ledger_table FOR EACH ROW EXECUTE FUNCTION _treasury_ledger_append_only();

CREATE TRIGGER after_redeem_code_insert_referral_ledger AFTER INSERT ON public.redeem_code_table FOR EACH ROW WHEN (((new.redeem_code_source = 'REFERRAL'::text) AND (new.redeem_code_amount > 0))) EXECUTE FUNCTION trg_fn_referral_bonus_ledger();

CREATE TRIGGER bank_draw_sample BEFORE INSERT ON public.question_bank_draft_table FOR EACH ROW EXECUTE FUNCTION _bank_draw_sample();

CREATE TRIGGER credit_keeps BEFORE INSERT ON public.redeem_code_table FOR EACH ROW WHEN ((new.redeem_code_expires IS NOT NULL)) EXECUTE FUNCTION _credit_keeps();

CREATE TRIGGER detect_user_transaction_to_update_balance AFTER INSERT OR DELETE OR UPDATE OF transaction_sender_status, transaction_receiver_status ON public.transaction_table FOR EACH ROW EXECUTE FUNCTION update_user_balance();

CREATE TRIGGER enforce_pool_capacity BEFORE INSERT ON public.pools_members_table FOR EACH ROW EXECUTE FUNCTION check_pool_capacity();

CREATE TRIGGER feed_no_reward BEFORE INSERT ON public.share_reward_table FOR EACH ROW EXECUTE FUNCTION _feed_no_reward();

CREATE TRIGGER feed_not_paid BEFORE UPDATE ON public.question_bank_draft_table FOR EACH ROW EXECUTE FUNCTION _feed_not_paid();

CREATE TRIGGER income_ledger_append_only BEFORE DELETE OR UPDATE ON public.income_ledger_table FOR EACH ROW EXECUTE FUNCTION _treasury_ledger_append_only();

CREATE TRIGGER least_amount BEFORE INSERT ON public.transaction_table FOR EACH ROW WHEN ((new.transaction_type = ANY (ARRAY['TransactionType.top_up'::text, 'TransactionType.buy_in'::text, 'TransactionType.withdraw'::text]))) EXECUTE FUNCTION _least_amount_guard();

CREATE TRIGGER notify_on_credit AFTER INSERT ON public.redeem_code_table FOR EACH ROW WHEN ((new.redeem_code_source = ANY (ARRAY['REFERRAL'::text, 'REPORT'::text]))) EXECUTE FUNCTION _notify_on_credit();

CREATE TRIGGER notify_on_friend AFTER INSERT OR UPDATE OF friend_status ON public.friend_table FOR EACH ROW EXECUTE FUNCTION _notify_on_friend();

CREATE TRIGGER notify_on_game AFTER UPDATE OF pools_completed_at, pools_job ON public.pools_table FOR EACH ROW EXECUTE FUNCTION _notify_on_game();

CREATE TRIGGER notify_on_money AFTER UPDATE OF transaction_receiver_status ON public.transaction_table FOR EACH ROW WHEN (((new.transaction_type = ANY (ARRAY['TransactionType.top_up'::text, 'TransactionType.withdraw'::text])) AND (new.transaction_receiver_status = ANY (ARRAY['TransactionStatus.success'::text, 'TransactionStatus.failed'::text])) AND (old.transaction_receiver_status IS DISTINCT FROM new.transaction_receiver_status))) EXECUTE FUNCTION _notify_on_money();

CREATE TRIGGER play_credit_release AFTER DELETE ON public.redeemable_table FOR EACH ROW EXECUTE FUNCTION _play_credit_release();

CREATE TRIGGER pools_scheduler_hook AFTER INSERT ON public.pools_table FOR EACH ROW EXECUTE FUNCTION begin_pool_update();

CREATE TRIGGER practice_taste AFTER INSERT ON public.practice_round_table FOR EACH ROW EXECUTE FUNCTION _practice_taste();

CREATE TRIGGER quiz_bank_one_way BEFORE UPDATE OF questions_bank ON public.questions_table FOR EACH ROW EXECUTE FUNCTION quiz_bank_one_way();

CREATE TRIGGER quiz_count_pool_members AFTER INSERT OR DELETE ON public.pools_members_table FOR EACH ROW EXECUTE FUNCTION quiz_count_pool_members();

CREATE TRIGGER quiz_start_full_pool AFTER UPDATE OF pools_status ON public.pools_table FOR EACH ROW WHEN (((old.pools_status = 'Pools.open'::text) AND (new.pools_status = 'Pools.sealed'::text))) EXECUTE FUNCTION quiz_start_full_pool();

CREATE TRIGGER quiz_void_instead_of_delete BEFORE DELETE ON public.transaction_table FOR EACH ROW WHEN (((old.transaction_type = 'TransactionType.quiz'::text) AND (old.transaction_receiver_status = 'TransactionStatus.pending'::text))) EXECUTE FUNCTION quiz_void_instead_of_delete();

CREATE TRIGGER role_grants_no_truncate BEFORE TRUNCATE ON public.role_grants FOR EACH STATEMENT EXECUTE FUNCTION role_grants_append_only();

CREATE TRIGGER role_grants_no_update_delete BEFORE DELETE OR UPDATE ON public.role_grants FOR EACH ROW EXECUTE FUNCTION role_grants_append_only();

CREATE TRIGGER seal_on_rename AFTER UPDATE OF users_names, users_username ON public.users_table FOR EACH ROW WHEN (((lower(regexp_replace(old.users_names, '\s+'::text, ' '::text, 'g'::text)) IS DISTINCT FROM lower(regexp_replace(new.users_names, '\s+'::text, ' '::text, 'g'::text))) OR (lower(old.users_username) IS DISTINCT FROM lower(new.users_username)))) EXECUTE FUNCTION _seal_on_rename();

CREATE TRIGGER security_audit_log_no_update BEFORE DELETE OR UPDATE ON public.security_audit_log FOR EACH ROW EXECUTE FUNCTION security_audit_log_immutable();

CREATE TRIGGER share_reward_on_claim AFTER UPDATE OF share_attempt_player ON public.share_attempt_table FOR EACH ROW WHEN ((old.share_attempt_guest AND (NOT new.share_attempt_guest))) EXECUTE FUNCTION _share_reward_on_claim();

CREATE TRIGGER share_reward_on_close AFTER UPDATE OF share_quiz_status ON public.share_quiz_table FOR EACH ROW WHEN (((old.share_quiz_status = 'open'::text) AND (new.share_quiz_status <> 'open'::text))) EXECUTE FUNCTION _share_reward_on_close();

CREATE TRIGGER share_reward_on_done AFTER UPDATE OF share_attempt_done ON public.share_attempt_table FOR EACH ROW WHEN (((old.share_attempt_done IS NULL) AND (new.share_attempt_done IS NOT NULL))) EXECUTE FUNCTION _share_reward_on_done();

CREATE TRIGGER treasury_ledger_append_only BEFORE DELETE OR UPDATE ON public.credit_treasury_ledger_table FOR EACH ROW EXECUTE FUNCTION _treasury_ledger_append_only();

CREATE TRIGGER treasury_on_credit BEFORE INSERT ON public.redeem_code_table FOR EACH ROW EXECUTE FUNCTION _treasury_on_credit();

CREATE TRIGGER treasury_on_seat AFTER UPDATE OF redeemable_status ON public.redeemable_table FOR EACH ROW WHEN (((old.redeemable_status IS DISTINCT FROM 'RedeemableStatus.success'::text) AND (new.redeemable_status = 'RedeemableStatus.success'::text))) EXECUTE FUNCTION _treasury_on_seat();

CREATE TRIGGER treasury_on_settle AFTER UPDATE OF pools_ledger_written_at ON public.pools_table FOR EACH ROW WHEN (((old.pools_ledger_written_at IS NULL) AND (new.pools_ledger_written_at IS NOT NULL))) EXECUTE FUNCTION _treasury_on_settle();

CREATE TRIGGER trg_bonus_ledger_achievements_progress BEFORE UPDATE ON public.achievements_progress_table FOR EACH ROW EXECUTE FUNCTION handle_bonus_ledger_on_reward();

CREATE TRIGGER trg_bonus_ledger_daily_streaks BEFORE UPDATE ON public.daily_streaks_table FOR EACH ROW EXECUTE FUNCTION handle_bonus_ledger_on_reward();

CREATE TRIGGER trg_bonus_ledger_mission_progress BEFORE UPDATE ON public.mission_progress_table FOR EACH ROW EXECUTE FUNCTION handle_bonus_ledger_on_reward();

CREATE TRIGGER trg_friend_on_referral AFTER INSERT OR UPDATE OF users_referred_id ON public.users_table FOR EACH ROW EXECUTE FUNCTION trg_fn_friend_on_referral();

CREATE TRIGGER trigger_flag_suspicious_user AFTER INSERT ON public.fraud_logs FOR EACH ROW EXECUTE FUNCTION flag_suspicious_user();

CREATE TRIGGER update_wallet_balance_after_ledger_insert AFTER INSERT ON public.wallet_ledger_table FOR EACH ROW EXECUTE FUNCTION update_wallet_balance_from_ledger();

CREATE TRIGGER withdraw_hold BEFORE INSERT ON public.transaction_table FOR EACH ROW WHEN ((new.transaction_type = 'TransactionType.withdraw'::text)) EXECUTE FUNCTION _withdraw_hold_guard();

-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================

ALTER TABLE public._earned_roles_migration ENABLE ROW LEVEL SECURITY;

ALTER TABLE public._unused_category_group_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.achievements_progress_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.achievements_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.ad_account_ledger_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.ad_account_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.advert_campaign_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.advert_report_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.advert_view_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.age_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.answer_report_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.backup_run_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.balance_clear_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.challenge_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.client_error_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.content_translation_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.content_translator_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.contributor_earning_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.count_roll_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.country_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.credit_pot_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.credit_treasury_ledger_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.credit_treasury_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.daily_fact_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.daily_streaks_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.engagement_levels_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.features_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_event_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_mark_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_quiz_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_search_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_seen_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_setting_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_subject_taste_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_taste_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.feed_topic_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.first_game_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.flutterwave_customer_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.fraud_logs ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.friend_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.game_mode_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.gender_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.gift_claim_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.gift_code_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.giveback_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.goal_done_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.goal_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.grow_from_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.grow_link_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.grow_open_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.grow_play_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.grow_run_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.grow_told_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.guardian_consent_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.help_agent_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.help_article_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.help_key_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.help_look_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.help_status_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.hunt_code_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.hunt_find_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.hunt_guess_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.hunt_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.income_envelope_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.income_ledger_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.invite_bonus_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.invite_earning_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.label_ticket_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.label_worker_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.language_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.level_credit_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.maker_count_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.media_operation_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.mission_progress_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.mission_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.money_watch_run_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.money_watch_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.newsletter_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.notification_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.open_wait_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.option_tracker_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.options_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pairing_flag_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.payment_details_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.payment_method_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.payment_profile_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.payment_wallet_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.personalized_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.picture_desk_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.platform_config_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.play_credit_hold_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.play_credit_setting_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.play_grant_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pools_members_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pools_question_serve_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pools_question_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.pools_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.practice_answer_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.practice_round_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.prize_hold_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.push_device_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_bank_category_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_bank_draft_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_bank_topic_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_correction_pay_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_correction_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_draft_log_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_time_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_tracker_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.question_type_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.questions_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.redeem_code_rule_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.redeem_code_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.redeemable_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.redirect_consume_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.redirect_link_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.reel_post_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.reel_setting_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.reel_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.reminder_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.reports_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.reward_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.role_grants ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.role_requests ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.role_requirements ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.roles_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.scheduled_game_pool_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.scheduled_game_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.seat_device_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.security_audit_log ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.session_devices ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.session_locks ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_answer_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_attempt_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_claim_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_comment_report_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_comment_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_group_member_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_group_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_option_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_question_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_quiz_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_reward_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.share_reward_winner_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.sign_in_try_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.sign_up_ticket_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.staff_change_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.staff_pass_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.staff_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.statement_turn_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.story_end_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.subject_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.suspicious_activities ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tell_us_line_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.tell_us_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.topic_category_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.topic_count_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.topic_settings_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.topics_metrics_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.topics_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.transaction_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.user_engagement_progress_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.users_followers_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.users_settings_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.users_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.verified_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.verify_request_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.wallet_balance_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.wallet_ledger_table ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Admin can view fraud logs" ON public.fraud_logs AS PERMISSIVE FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM (users_table u
     JOIN roles_table r ON ((u.roles_id = r.roles_id)))
  WHERE ((u.users_id = auth.uid()) AND (r.roles_checker = ANY (ARRAY['Roles.administrator'::text, 'Roles.manager'::text]))))));

CREATE POLICY "Admin can view suspicious activities" ON public.suspicious_activities AS PERMISSIVE FOR ALL TO public USING ((EXISTS ( SELECT 1
   FROM (users_table u
     JOIN roles_table r ON ((u.roles_id = r.roles_id)))
  WHERE ((u.users_id = auth.uid()) AND (r.roles_checker = ANY (ARRAY['Roles.administrator'::text, 'Roles.manager'::text]))))));

CREATE POLICY "Enable delete for authenticated users only" ON public.media_operation_table AS PERMISSIVE FOR DELETE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable delete for authenticated users only" ON public.pools_members_table AS PERMISSIVE FOR DELETE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable delete for authenticated users only" ON public.pools_question_table AS PERMISSIVE FOR DELETE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable delete for authenticated users only" ON public.redeemable_table AS PERMISSIVE FOR DELETE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.achievements_progress_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.daily_streaks_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.giveback_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.media_operation_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.mission_progress_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.option_tracker_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.options_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.payment_details_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.payment_profile_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.personalized_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.pools_members_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.pools_question_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.pools_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.question_time_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.question_tracker_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.question_type_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.questions_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.redeemable_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.redirect_consume_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.topic_category_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.topic_settings_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.topics_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.user_engagement_progress_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable insert for authenticated users only" ON public.users_followers_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable read access for all users" ON public._unused_category_group_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.achievements_progress_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.achievements_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.age_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.challenge_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.country_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.daily_streaks_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.engagement_levels_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.features_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.game_mode_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.gender_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.giveback_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.language_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.media_operation_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.mission_progress_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.mission_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.option_tracker_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.options_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.payment_details_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.payment_method_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.payment_profile_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.payment_wallet_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.personalized_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.pools_members_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.pools_question_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.pools_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.question_time_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.question_tracker_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.question_type_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.questions_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.redeem_code_rule_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.redeem_code_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.redeemable_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.redirect_consume_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.redirect_link_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.reward_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.roles_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.topic_category_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.topic_settings_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.topics_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.user_engagement_progress_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable read access for all users" ON public.users_followers_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Enable select for authenticated users" ON public.giveback_table AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Enable update for authenticated users only" ON public.achievements_progress_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.daily_streaks_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.features_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.mission_progress_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.options_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.payment_details_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.payment_profile_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.pools_members_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.pools_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.question_tracker_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.questions_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.redeemable_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.topic_category_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.topics_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users only" ON public.user_engagement_progress_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable update for authenticated users" ON public.giveback_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Public users are viewable by everyone." ON public.users_table AS PERMISSIVE FOR SELECT TO public USING (true);

CREATE POLICY "Service Role For all" ON public.wallet_ledger_table AS PERMISSIVE FOR ALL TO service_role USING (true);

CREATE POLICY "Service role can insert fraud logs" ON public.fraud_logs AS PERMISSIVE FOR INSERT TO service_role WITH CHECK (true);

CREATE POLICY "Users can insert their own profile." ON public.users_table AS PERMISSIVE FOR INSERT TO public WITH CHECK ((( SELECT auth.uid() AS uid) = users_id));

CREATE POLICY "Users can update own profile." ON public.users_table AS PERMISSIVE FOR UPDATE TO public USING ((( SELECT auth.uid() AS uid) = users_id));

CREATE POLICY ax_no_guests ON public._earned_roles_migration AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public._unused_category_group_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.achievements_progress_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.achievements_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.age_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.challenge_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.country_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.daily_streaks_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.engagement_levels_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.features_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.fraud_logs AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.game_mode_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.gender_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.giveback_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.language_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.media_operation_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.mission_progress_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.mission_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.newsletter_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.option_tracker_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.options_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.payment_details_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.payment_method_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.payment_profile_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.payment_wallet_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.personalized_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.platform_config_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.pools_members_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.pools_question_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.pools_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.question_time_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.question_tracker_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.question_type_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.questions_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.redeem_code_rule_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.redeem_code_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.redeemable_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.redirect_consume_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.redirect_link_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.reports_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.reward_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.role_grants AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.role_requests AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.role_requirements AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.roles_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.security_audit_log AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.session_devices AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.session_locks AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.share_answer_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.share_attempt_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.share_claim_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.share_comment_report_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.share_comment_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.share_option_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.share_question_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.share_quiz_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.suspicious_activities AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.topic_category_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.topic_settings_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.topics_metrics_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.topics_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.transaction_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.user_engagement_progress_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.users_followers_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.users_settings_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.users_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.wallet_balance_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON public.wallet_ledger_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_private_rooms ON public.pools_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING (((COALESCE(current_setting('request.path'::text, true), ''::text) ~~ '/rpc/%'::text) OR (pools_auth = 'PoolAuth.public'::text) OR _in_pool(pools_id)));

CREATE POLICY ax_rpc_only_delete ON public._unused_category_group_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.achievements_progress_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.achievements_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.age_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.challenge_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.country_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.daily_streaks_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.engagement_levels_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.features_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.fraud_logs AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.game_mode_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.gender_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.giveback_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.language_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.media_operation_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.mission_progress_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.mission_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.option_tracker_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.options_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.payment_details_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.payment_method_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.payment_profile_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.payment_wallet_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.personalized_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.platform_config_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.pools_members_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.pools_question_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.pools_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.question_time_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.question_tracker_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.question_type_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.questions_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.redeem_code_rule_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.redeem_code_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.redeemable_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.redirect_consume_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.redirect_link_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.reports_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.reward_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.roles_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.session_devices AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.session_locks AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.suspicious_activities AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.topic_category_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.topic_settings_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.topics_metrics_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.topics_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.transaction_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.user_engagement_progress_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.users_followers_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.users_settings_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.users_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.wallet_balance_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON public.wallet_ledger_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public._unused_category_group_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.achievements_progress_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.achievements_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.age_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.challenge_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.country_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.daily_streaks_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.engagement_levels_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.features_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.fraud_logs AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.game_mode_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.gender_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.giveback_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.language_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.media_operation_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.mission_progress_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.mission_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.option_tracker_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.options_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.payment_details_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.payment_method_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.payment_profile_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.payment_wallet_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.personalized_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.platform_config_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.pools_members_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.pools_question_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.pools_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.question_time_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.question_tracker_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.question_type_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.questions_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.redeem_code_rule_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.redeem_code_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.redeemable_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.redirect_consume_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.redirect_link_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.reports_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.reward_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.roles_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.session_devices AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.session_locks AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.suspicious_activities AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.topic_category_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.topic_settings_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.topics_metrics_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.topics_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.transaction_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.user_engagement_progress_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.users_followers_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.users_settings_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.users_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.wallet_balance_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON public.wallet_ledger_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.achievements_progress_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.daily_streaks_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.giveback_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.media_operation_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.mission_progress_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.option_tracker_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.options_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.payment_details_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.payment_profile_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.personalized_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.pools_members_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.pools_question_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.question_tracker_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.questions_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.redeem_code_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.redeemable_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.redirect_consume_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.redirect_link_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.topic_settings_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.topics_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.user_engagement_progress_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.users_followers_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON public.users_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public._unused_category_group_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.achievements_progress_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.achievements_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.age_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.challenge_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.country_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.daily_streaks_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.engagement_levels_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.features_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.fraud_logs AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.game_mode_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.gender_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.giveback_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.language_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.media_operation_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.mission_progress_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.mission_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.option_tracker_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.options_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.payment_details_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.payment_method_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.payment_profile_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.payment_wallet_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.personalized_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.platform_config_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.pools_members_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.pools_question_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.pools_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.question_time_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.question_tracker_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.question_type_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.questions_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.redeem_code_rule_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.redeem_code_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.redeemable_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.redirect_consume_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.redirect_link_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.reports_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.reward_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.roles_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.session_devices AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.session_locks AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.suspicious_activities AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.topic_category_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.topic_settings_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.topics_metrics_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.topics_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.transaction_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.user_engagement_progress_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.users_followers_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.users_settings_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.users_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.wallet_balance_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON public.wallet_ledger_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_visitors_rpc_only ON public.pools_table AS RESTRICTIVE FOR SELECT TO anon USING ((COALESCE(current_setting('request.path'::text, true), ''::text) ~~ '/rpc/%'::text));

CREATE POLICY platform_config_service_only ON public.platform_config_table AS PERMISSIVE FOR ALL TO service_role USING (true);

CREATE POLICY role_requirements_read ON public.role_requirements AS PERMISSIVE FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY tx_select_own ON public.transaction_table AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM payment_profile_table p
  WHERE ((p.users_id = auth.uid()) AND (p.payment_profile_id = ANY (ARRAY[transaction_table.payment_profile_sender_id, transaction_table.payment_profile_receiver_id]))))));
