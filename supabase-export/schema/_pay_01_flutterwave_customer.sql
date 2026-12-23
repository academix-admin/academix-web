-- _pay_01_flutterwave_customer: each user's Flutterwave v4 customer id, created once and reused (23 Dec 2026).
-- v4 refuses a second customer with the same email (409 CUSTOMER_ALREADY_EXISTS), and bank-transfer top-ups
-- need the customer for their one-time virtual account. Written by make_payment (service role) only.
BEGIN;
CREATE TABLE IF NOT EXISTS public.flutterwave_customer_table (
  users_id    uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  customer_id text NOT NULL UNIQUE,
  email       text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.flutterwave_customer_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.flutterwave_customer_table FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.flutterwave_customer_table TO service_role;
COMMENT ON TABLE public.flutterwave_customer_table IS '_pay_01: Flutterwave v4 customer per user (make_payment, service role only).';
COMMIT;
