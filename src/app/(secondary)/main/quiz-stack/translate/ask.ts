import { supabaseBrowser } from '@/lib/supabase/client';

/** One call; null when it did not get through. */
export async function ask<T extends { status: string }>(fn: string, args: Record<string, unknown> = {}): Promise<T | null> {
  try { const { data, error } = await supabaseBrowser.rpc(fn, args); return error || !data?.status ? null : (data as T); } catch { return null; }
}
