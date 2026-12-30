-- Schema: personal
-- Project: iewqfmkngcgayxbbnpiz  (read-only mirror via Management API)
-- NOTE: functions live in ../functions/personal/*.sql

CREATE SCHEMA IF NOT EXISTS personal;

-- ============================================================
-- TABLES
-- ============================================================

CREATE TABLE personal.phone_code_table (
  code_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL,
  phone text NOT NULL,
  code_hash text NOT NULL,
  place text NOT NULL,
  tries integer NOT NULL DEFAULT 0,
  sent_at timestamp with time zone NOT NULL DEFAULT now(),
  used_at timestamp with time zone,
  request_id bigint
);

CREATE TABLE personal.phone_proof_table (
  users_id uuid NOT NULL,
  phone text NOT NULL,
  proved_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE personal.users_balance_table (
  users_balance_amount numeric NOT NULL DEFAULT 0.0,
  users_balance_updated_at text NOT NULL DEFAULT now(),
  users_balance_created_at text NOT NULL DEFAULT now(),
  users_id uuid NOT NULL,
  users_balance_referral_block timestamp with time zone
);

CREATE TABLE personal.users_login_pin_table (
  users_id uuid NOT NULL,
  pin_hash text,
  users_login_pin_created_at text NOT NULL DEFAULT now(),
  users_login_pin_updated_at text DEFAULT now(),
  failed_attempts integer DEFAULT 0,
  locked_until timestamp with time zone,
  withdraw_hold_until timestamp with time zone
);

-- ============================================================
-- CONSTRAINTS (PK, UNIQUE, CHECK, FK)
-- ============================================================

ALTER TABLE personal.users_login_pin_table ADD CONSTRAINT users_login_pin_table_pkey PRIMARY KEY (users_id);

ALTER TABLE personal.phone_code_table ADD CONSTRAINT phone_code_table_pkey PRIMARY KEY (code_id);

ALTER TABLE personal.users_balance_table ADD CONSTRAINT users_balance_table_pkey PRIMARY KEY (users_id);

ALTER TABLE personal.phone_proof_table ADD CONSTRAINT phone_proof_table_pkey PRIMARY KEY (users_id);

ALTER TABLE personal.phone_proof_table ADD CONSTRAINT phone_proof_table_phone_key UNIQUE (phone);

ALTER TABLE personal.phone_proof_table ADD CONSTRAINT phone_proof_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE personal.users_balance_table ADD CONSTRAINT users_balance_table_users_id_fkey1 FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE personal.users_login_pin_table ADD CONSTRAINT users_login_pin_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE personal.users_balance_table ADD CONSTRAINT users_balance_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE personal.users_login_pin_table ADD CONSTRAINT users_login_pin_table_users_id_fkey1 FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

ALTER TABLE personal.phone_code_table ADD CONSTRAINT phone_code_table_users_id_fkey FOREIGN KEY (users_id) REFERENCES users_table(users_id) ON DELETE CASCADE;

-- ============================================================
-- INDEXES
-- ============================================================

CREATE INDEX phone_code_phone_idx ON personal.phone_code_table USING btree (phone, sent_at);

CREATE INDEX phone_code_place_idx ON personal.phone_code_table USING btree (place, sent_at);

CREATE INDEX phone_code_sent_idx ON personal.phone_code_table USING btree (sent_at);

CREATE INDEX phone_code_user_idx ON personal.phone_code_table USING btree (users_id, sent_at DESC);

-- ============================================================
-- TRIGGERS
-- ============================================================

CREATE TRIGGER pin_told AFTER UPDATE OF pin_hash ON personal.users_login_pin_table FOR EACH ROW WHEN (((old.pin_hash IS NOT NULL) AND (new.pin_hash IS NOT NULL) AND (new.pin_hash <> old.pin_hash) AND (NOT (new.withdraw_hold_until IS DISTINCT FROM old.withdraw_hold_until)))) EXECUTE FUNCTION _notify_on_secret();

-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================

ALTER TABLE personal.phone_code_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE personal.phone_proof_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE personal.users_balance_table ENABLE ROW LEVEL SECURITY;

ALTER TABLE personal.users_login_pin_table ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Enable insert for authenticated users only" ON personal.users_balance_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY "Enable select for authenticated users only" ON personal.users_balance_table AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Enable update for authenticated users only" ON personal.users_balance_table AS PERMISSIVE FOR UPDATE TO authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_no_guests ON personal.users_balance_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_no_guests ON personal.users_login_pin_table AS RESTRICTIVE FOR ALL TO authenticated USING ((NOT ( SELECT is_guest() AS is_guest))) WITH CHECK ((NOT ( SELECT is_guest() AS is_guest)));

CREATE POLICY ax_rpc_only_delete ON personal.users_balance_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_delete ON personal.users_login_pin_table AS RESTRICTIVE FOR DELETE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON personal.users_balance_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_insert ON personal.users_login_pin_table AS RESTRICTIVE FOR INSERT TO anon, authenticated WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_select ON personal.users_balance_table AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON personal.users_balance_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));

CREATE POLICY ax_rpc_only_update ON personal.users_login_pin_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated USING ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text)) WITH CHECK ((current_setting('request.path'::text, true) ~~ '/rpc/%'::text));
