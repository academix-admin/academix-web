import { useCallback, useState } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { readReminder, setReminder, type ReminderState } from '@/lib/notices/reminder';

/** The 8pm reminder switch, one key for both places that show it (tonight's card, the notifications page). */
export function useReminder(lang: string) {
  const [state, demand, set] = useDemandState<ReminderState>('hidden', { key: 'reminder-tonight', scope: 'secondary_flow', persist: false });
  const [saving, setSaving] = useState(false);
  const [failed, setFailed] = useState(false);
  const load = useCallback(() => { demand(async ({ set: put }) => put(await readReminder())); }, [demand]);
  const toggle = useCallback(async () => {
    if (saving) return;
    setSaving(true); setFailed(false);
    const now = await setReminder(state !== 'on', lang);
    setSaving(false);
    if (now) set(now); else setFailed(true);
  }, [saving, state, lang, set]);
  return { reminder: state ?? 'hidden', load, toggle, saving, failed };
}
