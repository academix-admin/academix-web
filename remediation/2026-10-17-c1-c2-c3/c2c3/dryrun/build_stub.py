"""Build a minimal stand-in of the academix-web objects 02_migration.sql touches, in a plain Postgres
container: Supabase-like roles, auth.uid()/auth.jwt(), the redirect + payment tables, their live
policies and grants as observed on 2026-10-17, and the four functions exactly as mirrored."""
import sys
FN = r"C:\Users\ajibe\StudioProjects\academix-project\academix-web\supabase-export\functions\public"

def mirror(name):
    s = open(f"{FN}\\{name}.sql", encoding="utf-8").read().replace("\r\n", "\n")
    s = s[s.index("CREATE OR REPLACE FUNCTION"):].rstrip()
    return s if s.endswith(";") else s + ";"

out = [r"""
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN BYPASSRLS;
CREATE ROLE authenticator NOINHERIT LOGIN; GRANT anon, authenticated, service_role TO authenticator;
CREATE SCHEMA auth; CREATE SCHEMA personal; CREATE SCHEMA extensions;
GRANT USAGE ON SCHEMA public, auth, personal TO anon, authenticated, service_role;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$
  select coalesce(nullif(current_setting('request.jwt.claim', true), ''), nullif(current_setting('request.jwt.claims', true), ''))::jsonb $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA auth TO anon, authenticated, service_role;

CREATE TABLE public.users_table (users_id uuid PRIMARY KEY, users_username text NOT NULL, users_names text NOT NULL,
  users_email text NOT NULL, users_dob text NOT NULL, users_sex text NOT NULL, roles_id uuid NOT NULL, country_id uuid NOT NULL,
  language_id uuid NOT NULL, users_phone text NOT NULL, users_login_type text NOT NULL);
CREATE TABLE public.redirect_link_table (redirect_link_id text PRIMARY KEY, redirect_link_value text NOT NULL UNIQUE,
  created_at text NOT NULL DEFAULT now());
CREATE TABLE public.redirect_consume_table (
  redirect_consume_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  users_id uuid REFERENCES public.users_table(users_id) ON DELETE CASCADE,
  redirect_link_id text NOT NULL REFERENCES public.redirect_link_table(redirect_link_id) ON DELETE CASCADE,
  redirect_consume_used boolean DEFAULT false,
  redirect_consume_created_at text NOT NULL DEFAULT now(),
  redirect_consume_expires_at text, redirect_consume_query text);
CREATE TABLE public.transaction_table (
  transaction_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), transaction_type text,
  transaction_sender_amount numeric, transaction_fee numeric, transaction_receiver_amount numeric,
  transaction_sender_status text NOT NULL DEFAULT 'TransactionStatus.pending',
  transaction_receiver_status text NOT NULL DEFAULT 'TransactionStatus.pending',
  transaction_sender_reference text, transaction_receiver_reference text, transaction_external_id text,
  transaction_service text, transaction_updated_at timestamptz, transaction_retry_status boolean,
  transaction_external_fee numeric, transaction_ledger_status text);

ALTER TABLE public.redirect_link_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.redirect_consume_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transaction_table ENABLE ROW LEVEL SECURITY;
GRANT ALL ON ALL TABLES IN SCHEMA public TO anon, authenticated, service_role;

-- policies exactly as read live on 2026-10-17
CREATE POLICY "Enable insert for authenticated users only" ON public.redirect_consume_table AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (current_setting('request.path', true) ~~ '/rpc/%');
CREATE POLICY "Enable read access for all users" ON public.redirect_consume_table AS PERMISSIVE FOR SELECT TO public USING (true);
CREATE POLICY "Enable read access for all users" ON public.redirect_link_table AS PERMISSIVE FOR SELECT TO public USING (true);
CREATE POLICY ax_rpc_only_update ON public.transaction_table AS RESTRICTIVE FOR UPDATE TO anon, authenticated
  USING (current_setting('request.path', true) ~~ '/rpc/%') WITH CHECK (current_setting('request.path', true) ~~ '/rpc/%');
"""]
for f, sig in [("create_redirect_consumer", "(text,text)"), ("fetch_redirect_links", "(text[])"),
               ("consume_redirect", "(uuid)"), ("update_user_payment", "(text,numeric,text,text,text,text,text,numeric)")]:
    out.append(mirror(f))
    out.append(f"ALTER FUNCTION public.{f}{sig} SET search_path = public, extensions, personal;")
    out.append(f"GRANT EXECUTE ON FUNCTION public.{f}{sig} TO anon, authenticated, service_role;")
open(sys.argv[1], "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")
print("stub written")
