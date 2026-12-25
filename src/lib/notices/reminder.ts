import { supabaseBrowser } from '@/lib/supabase/client';

/**
 * "Remind me before the 8pm game" (ACADEMIX_PLAN Part X, row 5; _launch_03): the switch belongs to the account,
 * the browser's push address to this device, so it reads as on only when both are.
 * Hidden where it cannot work: a browser without push, no public key set, or a server without it yet.
 */
export type ReminderState = 'hidden' | 'off' | 'on' | 'blocked';
const KEY = process.env.NEXT_PUBLIC_PUSH_KEY ?? '';
const can = () => typeof window !== 'undefined' && !!KEY && 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;

const subscription = async () => (await (await navigator.serviceWorker.getRegistration('/sw.js'))?.pushManager.getSubscription()) ?? null;
const bytes = (b64: string) => Uint8Array.from(atob(b64.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));

export async function readReminder(): Promise<ReminderState> {
  if (!can()) return 'hidden';
  const { data, error } = await supabaseBrowser.rpc('reminder_get');
  if (error) return 'hidden';
  if (Notification.permission === 'denied') return 'blocked';
  return data?.on && (await subscription()) ? 'on' : 'off';
}

/** From a tap only: browsers refuse to ask otherwise. Returns where it ended up, or null when it failed. */
export async function setReminder(on: boolean, locale: string): Promise<ReminderState | null> {
  try {
    if (!on) {
      const sub = await subscription();
      const { error } = await supabaseBrowser.rpc('reminder_set', { p_on: false, p_address: sub?.endpoint ?? null });
      if (error) return null;
      await sub?.unsubscribe();
      return 'off';
    }
    if ((await Notification.requestPermission()) !== 'granted') return Notification.permission === 'denied' ? 'blocked' : 'off';
    await navigator.serviceWorker.register('/sw.js');
    const reg = await navigator.serviceWorker.ready;
    const sub = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(KEY) });
    const { data, error } = await supabaseBrowser.rpc('reminder_set', { p_on: true, p_kind: 'web', p_address: sub.endpoint, p_keys: sub.toJSON().keys, p_locale: locale });
    return error || data?.status !== 'Reminder.ok' ? null : 'on';
  } catch { return null; }
}

/** Signed out on this device: its address stops working, so nobody else here sees this account's notices. */
export async function dropReminderDevice(): Promise<void> {
  try { if (can()) await (await subscription())?.unsubscribe(); } catch { /* nothing to drop */ }
}
