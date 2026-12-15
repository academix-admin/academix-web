"""Build a minimal stand-in of the academix-web objects 02_migration.sql touches, for PGlite:
Supabase-like roles, auth.uid()/auth.jwt(), simplified gate_check()/translate(), the tables the
earned-roles functions read, and the three functions it replaces EXACTLY as mirrored in
supabase-export (so the md5 pre-assertions in 02 are checked against the real mirrored bodies)."""
import sys
from pathlib import Path

# The three functions as they were before the migration (the supabase-export mirror, frozen here on 2026-12-15).
FN = Path(__file__).resolve().parent / "original"


def mirror(name):
    s = (FN / f"{name}.sql").read_text(encoding="utf-8").replace("\r\n", "\n")
    s = s[s.index("CREATE OR REPLACE FUNCTION"):]
    # keep only the function itself (up to the closing $function$), not trailing grants
    end = s.index("$function$", s.index("$function$") + 10) + len("$function$")
    return s[:end] + ";"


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
CREATE FUNCTION public.tsid() RETURNS text LANGUAGE sql AS $$ select md5(random()::text) $$;

CREATE TABLE public.roles_table (
  roles_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  roles_created_at text NOT NULL DEFAULT now(),
  roles_is_public boolean NOT NULL DEFAULT false,
  roles_checker text NOT NULL,
  roles_identity jsonb NOT NULL,
  roles_level integer NOT NULL,
  roles_is_personal_entry boolean NOT NULL DEFAULT true,
  roles_access jsonb NOT NULL DEFAULT '{}'::jsonb,
  roles_buy_in numeric,
  roles_perks jsonb NOT NULL DEFAULT '{}'::jsonb);
CREATE TABLE public.users_table (
  users_id uuid PRIMARY KEY,
  users_username text NOT NULL DEFAULT 'u', users_names text NOT NULL DEFAULT 'u',
  users_email text NOT NULL DEFAULT 'u@test.invalid', users_dob text NOT NULL DEFAULT '1990-01-01',
  users_sex text NOT NULL DEFAULT 'x',
  roles_id uuid NOT NULL REFERENCES public.roles_table(roles_id),
  users_active boolean NOT NULL DEFAULT false, users_verified boolean NOT NULL DEFAULT false,
  country_id uuid NOT NULL DEFAULT gen_random_uuid(), language_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_created_at text NOT NULL DEFAULT now(), users_updated_at text NOT NULL DEFAULT now(),
  users_phone text NOT NULL DEFAULT '+000', users_login_type text NOT NULL DEFAULT 'UserLoginType.email',
  users_roles_access jsonb NOT NULL DEFAULT '{}'::jsonb, transaction_id uuid,
  users_activation_at timestamptz, translation_language_id uuid,
  translation_language_verified boolean NOT NULL DEFAULT false);
CREATE TABLE public.transaction_table (
  transaction_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), transaction_type text,
  transaction_receiver_amount numeric,
  transaction_sender_status text NOT NULL DEFAULT 'TransactionStatus.pending',
  transaction_receiver_status text NOT NULL DEFAULT 'TransactionStatus.pending');
CREATE TABLE public.question_tracker_table (
  question_tracker_id uuid PRIMARY KEY DEFAULT gen_random_uuid(), pools_question_id uuid NOT NULL DEFAULT gen_random_uuid(),
  users_id uuid NOT NULL, question_tracker_time_taken numeric NOT NULL DEFAULT 1,
  question_tracker_question_status text NOT NULL DEFAULT 'Question.submitted');
CREATE TABLE public.topic_category_table (topic_category_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  topic_category_created_by jsonb NOT NULL DEFAULT '{}', topic_category_reviewed_by jsonb NOT NULL DEFAULT '{}',
  approval_status jsonb NOT NULL DEFAULT '{}');
CREATE TABLE public.topics_table (topics_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  topics_created_by jsonb NOT NULL DEFAULT '{}', topics_reviewed_by jsonb NOT NULL DEFAULT '{}',
  approval_status jsonb NOT NULL DEFAULT '{}');
CREATE TABLE public.questions_table (questions_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  questions_created_by jsonb NOT NULL DEFAULT '{}', questions_reviewed_by jsonb NOT NULL DEFAULT '{}',
  approval_status jsonb NOT NULL DEFAULT '{}');
CREATE TABLE public.features_table (features_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  features_checker text NOT NULL, features_active boolean NOT NULL DEFAULT true);

ALTER TABLE public.users_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.roles_table ENABLE ROW LEVEL SECURITY;
CREATE POLICY roles_read ON public.roles_table FOR SELECT TO public USING (true);
GRANT ALL ON ALL TABLES IN SCHEMA public TO anon, authenticated, service_role;

-- Simplified stand-ins. The real gate_check also region- and feature-gates; only its identity
-- result (users_id = auth.uid() for a JWT caller) matters to the functions under test.
CREATE FUNCTION public.gate_check(p_feature text DEFAULT NULL, p_locale text DEFAULT 'en', p_user_id uuid DEFAULT NULL,
  p_country_override text DEFAULT NULL, p_ip inet DEFAULT NULL)
RETURNS TABLE(users_id uuid, country text, gender text, age text, status text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  select auth.uid(), null::text, null::text, null::text, null::text $$;
CREATE FUNCTION public.translate(translations jsonb, requested_locale text, fallback_locales text[] DEFAULT ARRAY['en'])
RETURNS TABLE(translation text, record jsonb) LANGUAGE sql STABLE AS $$
  select coalesce(translations->>requested_locale, translations->>'en'), translations $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated, service_role;
"""]
for f in ["fetch_roles", "fetch_user_activation_status", "check_role_verification"]:
    out.append(mirror(f))
# As read live on 2026-12-15 (01_precheck section 1).
out.append("ALTER FUNCTION public.fetch_roles(text) SET search_path = public, extensions, personal;")
out.append("ALTER FUNCTION public.check_role_verification(uuid, uuid) SET search_path = public, extensions, personal;")

out.append(r"""
-- Roles as on the live ladder (ACADEMIX_PLAN Part II section 1); buy-ins as recorded there.
INSERT INTO public.roles_table (roles_checker, roles_identity, roles_level, roles_is_public, roles_buy_in, roles_access) VALUES
  ('Roles.student',              '{"en":"Student"}', 1, true, 0, '{"play":true}'),
  ('Roles.creator',              '{"en":"Creator"}', 2, true, 11000, '{"create":true}'),
  ('Roles.reviewer',             '{"en":"Reviewer"}', 3, true, 15000, '{"review":true}'),
  ('Roles.academix_creator',     '{"en":"Academix creator"}', 4, true, 25000, '{}'),
  ('Roles.academix_reviewer',    '{"en":"Academix examiner"}', 5, true, 35000, '{}'),
  ('Roles.teacher',              '{"en":"Teacher"}', 6, true, 60000, '{}'),
  ('Roles.celebrity',            '{"en":"Celebrity"}', 7, true, 500000, '{}'),
  ('Roles.organization',         '{"en":"Organization"}', 8, true, 350000, '{}'),
  ('Roles.parent',               '{"en":"Parent"}', 9, true, 50000, '{}'),
  ('Roles.academic_institution', '{"en":"Academic institution"}', 10, true, 100000, '{}'),
  ('Roles.manager',              '{"en":"Manager"}', 11, false, NULL, '{}'),
  ('Roles.administrator',        '{"en":"Administrator"}', 12, false, NULL, '{}'),
  ('Roles.translator',           '{"en":"Translator"}', 13, true, 0, '{}');
INSERT INTO public.features_table (features_checker, features_active) VALUES ('Features.buy_in', true), ('Features.top_up', true);
""")
Path(sys.argv[1]).write_text("\n".join(out) + "\n", encoding="utf-8", newline="\n")
print("stub written")
