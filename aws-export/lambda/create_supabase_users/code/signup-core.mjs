import { isIP } from "node:net";

// create_supabase_users, the part that decides (ACADEMIX_PLAN D14). No AWS and no Supabase here:
// the handler passes its lookups in, so signup-core.test.mjs runs this with `node --test`.
//
// D14: sign-up never says whether an email or phone already has an account. An address that has one
// gets the same answer as a new sign-up, after the same minimum time, and its owner is told by email
// instead ("someone tried to create an Academix account with this address").

/** The one answer a sign-up gets when it did not fail on its input: created, or already someone's. */
export const SIGNUP_ANSWER = Object.freeze({ success: true, message: 'Verification code sent' });

/**
 * Every answer of SIGNUP_ANSWER waits until at least this long after the request arrived. Creating an
 * account (GoTrue signUp + sending the code + three inserts) takes about a second; finding an existing
 * one takes a few milliseconds. Without a floor the time alone would tell them apart.
 */
export const MIN_RESPONSE_MS = 2500;

/**
 * Who already holds this email or phone, as the addresses to tell. An email match tells the address
 * typed (it is that address's own inbox); a phone match tells the email of the account holding the
 * number. Any login type counts: an email held by a phone-login account is still taken.
 *
 * deps.accountEmailsByEmail(emails: string[]) -> Promise<string[]>   users_email IN (...)
 * deps.accountEmailsByPhone(phone: string)    -> Promise<string[]>   users_phone = ...
 */
export async function existingOwners({ email, phone }, deps) {
  const typed = String(email ?? '').trim();
  const lower = typed.toLowerCase();
  const tell = new Set();
  if (typed) {
    const byEmail = await deps.accountEmailsByEmail([...new Set([typed, lower])]);
    if (byEmail.length > 0) tell.add(lower);
  }
  if (phone) {
    for (const owner of await deps.accountEmailsByPhone(String(phone).trim())) {
      if (owner) tell.add(String(owner).trim().toLowerCase());
    }
  }
  return [...tell];
}

/**
 * GoTrue's own sign-up hides an existing address too: with confirmations on it returns a user with no
 * identities instead of an error. Treat that as "already someone's", never as a new account (inserting
 * a profile for it would fail, and the rollback would try to delete a user that is not ours).
 */
export function isExistingAuthUser(authUser) {
  return Array.isArray(authUser?.identities) && authUser.identities.length === 0;
}

/** GoTrue's other way of saying the address is taken (confirmations off): an error, not a user. */
export function isAlreadyRegisteredError(error) {
  if (!error) return false;
  const code = String(error.code ?? '').toLowerCase();
  return code === 'user_already_exists' || code === 'email_exists' || code === 'phone_exists'
    || /already (been )?registered|already exists/i.test(String(error.message ?? ''));
}

/** Waits out the rest of MIN_RESPONSE_MS since `startedAt`. */
export async function padResponse(startedAt, { now = Date.now, sleep = (ms) => new Promise((r) => setTimeout(r, ms)), min = MIN_RESPONSE_MS } = {}) {
  const left = min - (now() - startedAt);
  if (left > 0) await sleep(left);
}

/** The Lambda response for SIGNUP_ANSWER. */
export function signupAnswer() {
  return { statusCode: 200, body: JSON.stringify(SIGNUP_ANSWER) };
}

/** _signup_01: uses up the page's ticket. No ticket, a used one or an old one: no account. An error from the database is thrown, never taken as a yes. */
export async function takeTicket(db, ticket) {
  if (!/^[0-9a-f-]{36}$/i.test(String(ticket ?? ''))) return false;
  const { data, error } = await db.rpc('sign_up_take', { p_ticket: ticket });
  if (error) throw error;
  return data === true;
}

/** Whether this member may be emailed again today. When it cannot be known, they are not. */
export async function mayTell(db, email) {
  const { data, error } = await db.rpc('sign_up_may_tell', { p_email: email });
  return !error && data === true;
}

/** Supabase refused because too many asked at once (every sign-up comes from this service's few addresses): the person waits, nothing failed. */
export function isTooMany(error) {
  return error?.status === 429 || /rate_limit/.test(String(error?.code ?? ''));
}

/**
 * The person's own internet address, so Supabase counts each person's tries and not this service's. The website's server says whose
 * request it passes on (`x-person-address`); the app calls directly, and Amazon says who called. A made-up one gains nothing:
 * `sign_up_ticket` counts accounts by the address the database itself sees. null when it is not an address.
 */
export function personAddress(event) {
  const h = Object.fromEntries(Object.entries(event?.headers ?? {}).map(([k, v]) => [k.toLowerCase(), v]));
  const at = event?.requestContext?.identity?.sourceIp ?? event?.requestContext?.http?.sourceIp;
  return [h['x-person-address'], at].map((v) => String(v ?? '').split(',')[0].trim()).find((v) => isIP(v)) ?? null;
}

/** How to reach Supabase for one sign-up: with the person's address when there is a new-style secret key (only those may pass it on). null: as always. */
export function forPerson(secretKey, address) {
  if (!/^sb_secret_/.test(secretKey ?? '') || !address) return null;
  return [secretKey, { auth: { persistSession: false, autoRefreshToken: false }, global: { headers: { 'Sb-Forwarded-For': address } } }];
}

/** The answer without a ticket. */
export function waitAnswer() {
  return { statusCode: 429, body: JSON.stringify({ success: false, code: 'SIGNUP_WAIT', message: 'Please try again in a few minutes' }) };
}
