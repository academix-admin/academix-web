import { useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import { moneyMoved, rewardClaimed } from '@/lib/stacks/effects';

type Said = { text: string; good: boolean; phone?: boolean };

/** One box for any code: a player's gift first, then an older voucher. When a voucher has a password the same box asks for it. */
export function useVoucher() {
  const { t, lang } = useLanguage();
  const [text, setText] = useState(''), [code, setCode] = useState<string | null>(null), [busy, setBusy] = useState(false), [said, setSaid] = useState<Said | null>(null);
  const locked = code !== null;
  const over = (s: Said | null) => { setText(''); setCode(null); setSaid(s); };

  const add = async () => {
    const typed = text.trim();
    if (!typed || busy) return;
    setSaid(null); setBusy(true);
    try {
      if (!locked) {
        const { data, error } = await supabaseBrowser.rpc('gift_claim', { p_code: typed }), s = String(data?.status ?? '').replace('Gift.', '');
        if (error || !s) throw error ?? new Error('no answer');
        if (s === 'claimed') {
          over({ text: t('pcr_voucher_gift_claimed', { amount: String(data.amount), from: String(data.from ?? '') }), good: true });
          moneyMoved({ credit: Number(data.amount) || 0 });
          return;
        }
        if (s !== 'not_found') { setSaid({ text: t(s === 'not_signed_in' ? 'pcr_voucher_failed' : `pcr_voucher_gift_${s}`), good: false, phone: s === 'phone_needed' }); return; }
      }
      const { data, error } = await supabaseBrowser.rpc('claim_giveback_code', { p_giveback_code: code ?? typed, p_locale: lang, ...(locked ? { p_password: typed } : {}) }), s = String(data?.status ?? '').replace('Giveback.', '');
      if (error || !s) throw error ?? new Error('no answer');
      if (s === 'claimed') { over({ text: t('pcr_voucher_added'), good: true }); rewardClaimed(); return; }
      if (s === 'invalid_password' && !locked) { setCode(typed); setText(''); return; }
      setSaid({ text: t(`pcr_voucher_${s}`), good: false });
    } catch (e) {
      console.error('[PlayCredit]', e); setSaid({ text: t('pcr_voucher_error'), good: false });
    } finally { setBusy(false); }
  };
  return { text, type: (v: string) => { setText(locked ? v : v.toUpperCase()); setSaid(null); }, code, locked, busy, said, add, another: () => over(null) };
}
