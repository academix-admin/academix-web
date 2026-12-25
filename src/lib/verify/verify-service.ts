import { supabaseBrowser } from '@/lib/supabase/client';
import type { SealKind } from '@/components/Seal/Seal';

/** The round seal's server calls (`verify_*`, supabase-export/schema/_marks_01_verified.sql). The app's verify_rules.dart checks the same things. */
export type VerifyKind = 'person' | 'business';
export type VerifyReason = 'link' | 'name' | 'number' | 'other';
export type VerifyState = {
  seal: SealKind; ended: 'name' | 'examiner' | null; adult: boolean; code: string; name: string;
  request: { id: string; kind: VerifyKind; link: string; number: string | null; status: 'waiting' | 'declined'; reason: VerifyReason | null } | null;
};
export type VerifyItem = {
  id: string; kind: VerifyKind; link: string; number: string | null; at: string; code: string; user: string; name: string; username: string;
  image: string | null; mine: boolean; followers: number; quizzes: number; declined: number;
};
export const REASONS: VerifyReason[] = ['link', 'name', 'number', 'other'];
export const CAC_SEARCH = 'https://icrp.cac.gov.ng/public-search';

/** The server's own rules, so a mistake shows before sending. */
export const goodLink = (v: string) => { const s = v.trim(); return s.length <= 192 && /^(https?:\/\/)?([a-z0-9-]+\.)+[a-z]{2,}(\/[A-Za-z0-9._~/?=&%@+-]*)?$/i.test(s); };
export const goodNumber = (v: string) => /^(RC|BN|IT|LP|LLP)?[0-9]{3,9}$/.test(v.replace(/[^A-Za-z0-9]/g, '').toUpperCase());

type Result<T> = { ok: true; data: T } | { ok: false; error: string };
async function call<T>(fn: string, args: Record<string, unknown> = {}): Promise<Result<T>> {
  const { data, error } = await supabaseBrowser.rpc(fn, args);
  if (error) return { ok: false, error: error.message };
  return data?.status === 'Verify.ok' ? { ok: true, data: data as T } : { ok: false, error: String(data?.status ?? 'none') };
}
export const verifyService = {
  status: () => call<VerifyState>('verify_status'),
  send: (kind: VerifyKind, link: string, number: string) => call('verify_send', { p_kind: kind, p_link: link, p_number: kind === 'business' ? number : null }),
  withdraw: () => call('verify_withdraw'),
  queue: () => call<{ waiting: number; items: VerifyItem[] }>('verify_queue', { p_limit: 20 }),
  decide: (id: string, ok: boolean, reason: VerifyReason | null = null) => call('verify_decide', { p_request: id, p_ok: ok, p_reason: reason }),
};
