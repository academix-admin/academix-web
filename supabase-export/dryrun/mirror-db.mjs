// The live schema and functions, from this mirror, in an in-process Postgres (PGlite). Nothing here connects
// anywhere: a migration, its test and its rollback run against the real shapes before the owner sees them.
//   node dryrun/run.mjs _launch_01_open_game
import { readFileSync, readdirSync, existsSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { join, dirname } from 'node:path';

const HERE = dirname(fileURLToPath(import.meta.url));
export const ROOT = join(HERE, '..');
const PGLITE = [process.env.PGLITE_DIR, join(ROOT, '../node_modules/@electric-sql/pglite'),
  join(ROOT, '../remediation/2026-12-15-earned-roles/dryrun/node_modules/@electric-sql/pglite')].filter(Boolean);

const STUBS = `
CREATE ROLE anon NOLOGIN; CREATE ROLE authenticated NOLOGIN; CREATE ROLE service_role NOLOGIN BYPASSRLS; CREATE ROLE supabase_auth_admin NOLOGIN;
CREATE SCHEMA auth; CREATE SCHEMA extensions; CREATE SCHEMA vault; CREATE SCHEMA net; CREATE SCHEMA cron; CREATE SCHEMA storage;
GRANT USAGE ON SCHEMA public, auth, extensions, cron, net TO anon, authenticated, service_role;
CREATE TABLE auth.users (id uuid PRIMARY KEY, email text, raw_user_meta_data jsonb, raw_app_meta_data jsonb, is_anonymous boolean DEFAULT false, created_at timestamptz DEFAULT now(), last_sign_in_at timestamptz, encrypted_password varchar, updated_at timestamptz);
CREATE TABLE auth.sessions (id uuid PRIMARY KEY, user_id uuid, created_at timestamptz DEFAULT now(), updated_at timestamptz, ip inet, user_agent text, refreshed_at timestamp, not_after timestamptz, aal text);
CREATE TABLE auth.mfa_amr_claims (id uuid PRIMARY KEY, session_id uuid NOT NULL, created_at timestamptz NOT NULL, updated_at timestamptz NOT NULL, authentication_method text NOT NULL, UNIQUE (session_id, authentication_method));
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$ select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid $$;
CREATE FUNCTION auth.role() RETURNS text LANGUAGE sql STABLE AS $$ select auth.jwt() ->> 'role' $$;
CREATE TABLE vault.decrypted_secrets (name text, decrypted_secret text, id uuid DEFAULT gen_random_uuid());
CREATE VIEW vault.secrets AS SELECT id, name FROM vault.decrypted_secrets;
CREATE FUNCTION vault.create_secret(p text, n text, d text DEFAULT '') RETURNS uuid LANGUAGE sql AS 'INSERT INTO vault.decrypted_secrets (name, decrypted_secret) VALUES (n, p) RETURNING id';
CREATE FUNCTION vault.update_secret(i uuid, p text) RETURNS void LANGUAGE sql AS 'UPDATE vault.decrypted_secrets SET decrypted_secret = p WHERE id = i';
CREATE TABLE net.sent (id bigserial, url text, headers jsonb, body jsonb);
CREATE TABLE net._http_response (id bigint, status_code int, content_type text, headers jsonb, content text, timed_out bool, error_msg text, created timestamptz DEFAULT now());
CREATE FUNCTION net.http_post(url text, body jsonb DEFAULT '{}', params jsonb DEFAULT '{}', headers jsonb DEFAULT '{}', timeout_milliseconds int DEFAULT 5000)
  RETURNS bigint LANGUAGE sql AS $$ INSERT INTO net.sent(url, headers, body) VALUES (url, headers, body) RETURNING id $$;
CREATE FUNCTION net.http_get(url text, params jsonb DEFAULT '{}', headers jsonb DEFAULT '{}', timeout_milliseconds int DEFAULT 5000)
  RETURNS bigint LANGUAGE sql AS $$ INSERT INTO net.sent(url, headers) VALUES (url, headers) RETURNING id $$;
CREATE TABLE cron.job (jobid bigserial, jobname text UNIQUE, schedule text, command text, active boolean DEFAULT true);
CREATE FUNCTION cron.schedule(job_name text, sched text, cmd text) RETURNS bigint LANGUAGE sql AS
  $$ INSERT INTO cron.job(jobname, schedule, command) VALUES (job_name, sched, cmd) ON CONFLICT (jobname) DO UPDATE SET schedule = excluded.schedule, command = excluded.command RETURNING jobid $$;
CREATE FUNCTION cron.unschedule(job_name text) RETURNS boolean LANGUAGE sql AS $$ WITH d AS (DELETE FROM cron.job j WHERE j.jobname = job_name RETURNING 1) SELECT EXISTS (SELECT 1 FROM d) $$;
CREATE TABLE storage.buckets (id text PRIMARY KEY, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
CREATE TABLE storage.objects (id uuid DEFAULT gen_random_uuid(), bucket_id text, name text, owner_id text, created_at timestamptz DEFAULT now(), UNIQUE (bucket_id, name));
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY; GRANT USAGE ON SCHEMA storage TO anon, authenticated; GRANT ALL ON storage.objects TO anon, authenticated;
SET check_function_bodies = off;
`;

const strip = (s) => s.replace(/\r/g, '');
/** Splits SQL at top-level semicolons, leaving dollar-quoted bodies, strings and comments alone. */
export function statements(sql) {
  const out = []; let from = 0, i = 0;
  while (i < sql.length) {
    const c = sql[i];
    if (c === '-' && sql[i + 1] === '-') { i = sql.indexOf('\n', i); if (i < 0) break; }
    else if (c === "'" || c === '"') { i++; while (i < sql.length && sql[i] !== c) i++; i++; }
    else if (c === '$') { const m = /^\$[A-Za-z_]*\$/.exec(sql.slice(i, i + 40)); if (m) { const e = sql.indexOf(m[0], i + m[0].length); i = e < 0 ? sql.length : e + m[0].length; } else i++; }
    else if (c === ';') { out.push(sql.slice(from, ++i)); from = i; }
    else i++;
  }
  if (sql.slice(from).trim()) out.push(sql.slice(from));
  return out.filter((s) => s.replace(/--[^\n]*/g, '').trim().replace(/;$/, ''));
}

export async function mirrorDb({ verbose = false, skip = [] } = {}) {
  const dir = PGLITE.find((p) => existsSync(join(p, 'dist/index.js')));
  if (!dir) throw new Error('PGlite not found: set PGLITE_DIR to a folder holding @electric-sql/pglite');
  const { PGlite } = await import(pathToFileURL(join(dir, 'dist/index.js')));
  const ext = async (n) => { try { return (await import(pathToFileURL(join(dir, `dist/contrib/${n}.js`))))[n]; } catch { return null; } };
  const extensions = {};
  for (const n of ['pgcrypto', 'pg_trgm', 'uuid_ossp']) { const e = await ext(n); if (e) extensions[n] = e; }
  const db = new PGlite({ extensions });
  await db.exec(STUBS);
  for (const [n, q] of [['pgcrypto', 'pgcrypto'], ['pg_trgm', 'pg_trgm'], ['uuid_ossp', '"uuid-ossp"']]) if (extensions[n]) await db.exec(`CREATE EXTENSION IF NOT EXISTS ${q} SCHEMA extensions`);
  // No pgcrypto here: enough of it, from what Postgres has itself, for code that makes and hashes codes.
  if (!extensions.pgcrypto) await db.exec(`CREATE FUNCTION extensions.gen_random_bytes(n int) RETURNS bytea LANGUAGE sql AS $$ SELECT substr(uuid_send(gen_random_uuid()), 1, least(n, 6)) $$;
    CREATE FUNCTION extensions.digest(d text, kind text) RETURNS bytea LANGUAGE sql IMMUTABLE AS $$ SELECT sha256(convert_to(d, 'UTF8')) $$;`);
  await db.exec('SET search_path TO public, extensions, personal');
  // Order is discovered, not declared: whatever needs something that is not there yet waits for the next pass.
  let left = [];
  for (const s of ['personal', 'public']) left.push(...statements(strip(readFileSync(join(ROOT, `schema/${s}.sql`), 'utf8'))));
  for (const s of ['personal', 'public']) for (const f of readdirSync(join(ROOT, 'functions', s))) if (f.endsWith('.sql')) left.push(...statements(strip(readFileSync(join(ROOT, 'functions', s, f), 'utf8'))));
  // Tables, columns and triggers of applied migrations that the schema file has not been re-exported with yet.
  const bare = (s) => s.replace(/^\s*(--[^\n]*\n\s*)*/, '');
  for (const f of readdirSync(join(ROOT, 'schema')).sort()) {
    if (!/^_.*\.sql$/.test(f) || /\.(test|rollback|precheck)\.sql$/.test(f) || skip.includes(f.slice(0, -4)) || /^_(launch|feed|marks|public|reset|engine_03)/.test(f)) continue;
    for (const s of statements(strip(readFileSync(join(ROOT, 'schema', f), 'utf8')))) if (/^(CREATE TABLE|ALTER TABLE [^;]*ADD COLUMN|CREATE (OR REPLACE )?TRIGGER|INSERT INTO public\.platform_config_table)/i.test(bare(s))) left.push(s);
  }
  // Helper functions a migration made that have no file here (the export leaves some private ones out): the newest wins.
  const have = new Set(readdirSync(join(ROOT, 'functions/public')).map((f) => f.replace(/(__\d+)?\.sql$/, '')));
  const extra = new Map();
  for (const f of readdirSync(join(ROOT, 'schema')).sort()) {
    if (!/^_.*\.sql$/.test(f) || /\.(test|rollback|precheck)\.sql$/.test(f) || skip.includes(f.slice(0, -4)) || /^_(launch|feed|marks|public|reset)/.test(f)) continue;
    for (const s of statements(strip(readFileSync(join(ROOT, 'schema', f), 'utf8')))) {
      const m = /^CREATE (?:OR REPLACE )?FUNCTION (?:public\.)?(\w+)\s*\(/i.exec(bare(s));
      if (m && !have.has(m[1])) extra.set(m[1], bare(s).replace(/^CREATE FUNCTION/i, 'CREATE OR REPLACE FUNCTION'));
    }
  }
  left.push(...extra.values());
  const isFn = (s) => /CREATE OR REPLACE (FUNCTION|PROCEDURE)/.test(s);
  left.sort((a, b) => isFn(b) - isFn(a));
  let why = new Map();
  for (let pass = 0; pass < 8 && left.length; pass++) {
    const next = []; why = new Map();
    for (const s of left) { try { await db.exec(s); } catch (e) { next.push(s); why.set(s, e.message); } }
    if (next.length === left.length) break;
    left = next;
  }
  const missing = left.filter((s) => !/already exists|duplicate key/.test(why.get(s)));
  // Links between tables that an applied migration moved to another table.
  for (const f of readdirSync(join(ROOT, 'schema')).sort()) {
    if (!/^_.*\.sql$/.test(f) || /\.(test|rollback|precheck)\.sql$/.test(f) || skip.includes(f.slice(0, -4)) || /^_(launch|feed|marks|public|reset)/.test(f)) continue;
    for (const s of statements(strip(readFileSync(join(ROOT, 'schema', f), 'utf8')))) {
      const m = /^ALTER TABLE (?:ONLY )?([\w.]+)\s+ADD CONSTRAINT (\w+)\s+FOREIGN KEY/i.exec(bare(s));
      if (m) try { await db.exec(`BEGIN; ALTER TABLE ${m[1]} DROP CONSTRAINT IF EXISTS ${m[2]}; ${bare(s)}${bare(s).trim().endsWith(';') ? '' : ';'} COMMIT;`); if (verbose) console.log('  link moved:', m[2]); } catch { await db.exec('ROLLBACK'); }
    }
  }
  if (verbose) for (const s of missing) console.log('  not loaded:', s.replace(/--[^\n]*/g, '').trim().slice(0, 110).replace(/\s+/g, ' '), '=>', why.get(s));
  return { db, missing: missing.length };
}
