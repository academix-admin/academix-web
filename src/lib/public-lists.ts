/**
 * The lists every visitor sees the same (free practice topics, roles, prize splits, exchange rates), read on the web server with
 * the public key and kept near the visitor: ten thousand people arriving together cost the database one question, not ten thousand.
 * Never put a list here that depends on who asks: the first person's answer is everybody's answer.
 */
export type ListName = 'practice-topics' | 'roles' | 'payouts' | 'rates-in' | 'rates-out' | 'ways-in' | 'ways-out' | 'pictures' | 'help' | 'open';
type Ask = { fn: string; args: Record<string, unknown>; keep: number };

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const first = { sort_id: null };
const whole = (v: string | null) => (/^\d{1,4}$/.test(v ?? '') ? Number(v) : v === null ? 0 : null);
const id = (v: string | null) => (v && UUID.test(v) ? v.toLowerCase() : null);

/** What to ask the database, and how many seconds the answer is kept. null: not one of the lists, or not a fair question. */
export function listAsk(name: string, q: URLSearchParams): Ask | null {
  const p_locale = q.get('l') === 'fr' ? 'fr' : 'en';
  switch (name as ListName) {
    case 'practice-topics': {
      const skip = whole(q.get('skip')), find = (q.get('find') ?? '').trim().toLowerCase();
      if (skip === null || find.length > 60) return null;
      return { fn: 'practice_public_topics', args: { p_locale, ...(skip ? { p_skip: skip, p_limit_by: 30 } : {}), ...(find ? { p_search_key: find } : {}) }, keep: 300 };
    }
    case 'roles': return { fn: 'fetch_role_ladder_public', args: { p_locale }, keep: 600 };
    case 'payouts': {
      const challenge = id(q.get('challenge'));
      if (q.get('challenge') && !challenge) return null;
      return { fn: 'fetch_payout_data', args: { p_locale, p_challenge_id: challenge }, keep: 300 };
    }
    case 'rates-in': case 'rates-out':
      return { fn: name === 'rates-in' ? 'fetch_top_up_wallets' : 'fetch_withdraw_wallets', args: { p_limit_by: 100, p_after_wallets: first }, keep: 60 };
    case 'ways-in': case 'ways-out': {
      const wallet = id(q.get('wallet'));
      return wallet ? { fn: name === 'ways-in' ? 'fetch_top_up_methods' : 'fetch_withdraw_methods', args: { p_locale, p_limit_by: 100, p_wallet_id: wallet, p_after_methods: first }, keep: 300 } : null;
    }
    // Paid games open in Nigeria first: a visitor is shown what is open there.
    case 'open': return { fn: 'what_is_open', args: { p_country: 'ng' }, keep: 60 };
    case 'help': return { fn: 'help_public', args: { p_locale }, keep: 60 };
    case 'pictures': return { fn: 'picture_desk_public', args: {}, keep: 120 };
    default: return null;
  }
}

/** On a page: `const { data, error } = await publicList('roles', { l: lang })`, the same shape as the database client's answer. */
export async function publicList<T>(name: ListName, q: Record<string, string | number | null | undefined> = {}): Promise<{ data: T | null; error: Error | null }> {
  const at = new URLSearchParams();
  // One order and no blanks, so the same question is always the same address.
  for (const k of Object.keys(q).sort()) if (q[k] !== null && q[k] !== undefined && q[k] !== '' && q[k] !== 0) at.set(k, String(q[k]));
  try {
    const res = await fetch(`/api/lists/${name}?${at}`, { signal: AbortSignal.timeout(20_000) });
    return res.ok ? { data: (await res.json()) as T, error: null } : { data: null, error: new Error(`list ${name}: ${res.status}`) };
  } catch (e) { return { data: null, error: e instanceof Error ? e : new Error(String(e)) }; }
}
