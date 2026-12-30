import { useCallback, useEffect, useRef, useState } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { usePhoneState } from '@/lib/stacks/phone-stack';
import { phoneChanged } from '@/lib/stacks/effects';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserData } from '@/models/user-data';
import { PIN_LENGTH } from '@/utils/pin-rules';
import { countryOf, isWhole, localDigits, readSays, wholeNumber, type PhoneCountry, type PhoneSays } from '@/lib/phone/phone-rules';

export type PhoneStep = 'number' | 'code' | 'done';
/** What is said under the field or the boxes; `n` is what the words count (tries left). */
export type PhoneSaid = { what: PhoneSays; n?: number } | null;

/** The phone page's state: the number, the code on its way, and what the server said. While codes are off it only saves the number. */
export function useConfirmPhone() {
  const { lang } = useLanguage();
  const { userData, userData$ } = useUserData();
  const { phone, failed, reload } = usePhoneState();
  const [countries, demandCountries] = useDemandState<PhoneCountry[] | null>(null, { key: `phone-countries:${lang}`, scope: 'secondary_flow', persist: true, ttl: 86_400_000, deps: [lang] });
  const [step, setStep] = useState<PhoneStep>('number');
  const [picked, setPicked] = useState<PhoneCountry | null>(null);
  const [typed, setTyped] = useState<string | null>(null);     // null: as it is on the account
  const [sentTo, setSentTo] = useState('');
  const [againAt, setAgainAt] = useState(0), [left, setLeft] = useState(0);
  const [code, setCode] = useState(''), [turn, setTurn] = useState(0);
  const [busy, setBusy] = useState(false), [said, setSaid] = useState<PhoneSaid>(null), [again, setAgain] = useState(false);
  const alive = useRef(true), working = useRef(false);
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);

  const loadCountries = useCallback(() => {
    void demandCountries(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('fetch_country', { p_locale: lang });
      if (error) return console.error('[phone] countries', error);
      set([...((data ?? []) as PhoneCountry[])].sort((a, b) => a.country_identity.localeCompare(b.country_identity, lang)));
    });
  }, [demandCountries, lang]);
  useEffect(loadCountries, [loadCountries]);

  const mine = userData?.usersPhone ?? '', all = countries ?? [];
  const country = picked ?? countryOf(mine, all) ?? all.find((c) => c.country_id === userData?.countryId) ?? null;
  const local = typed ?? (country && countryOf(mine, [country]) ? localDigits(mine, country) : ''), whole = country && isWhole(local, country) ? wholeNumber(local, country) : null;
  const on = !!phone?.on, proved = !!phone?.proved && whole === mine;

  // A code already on its way (a reload, or back from WhatsApp in a tab the phone had closed): straight to the boxes.
  const waiting = phone?.waiting, looked = useRef(false);
  useEffect(() => {
    if (!waiting || looked.current || step !== 'number' || Date.now() - waiting.read_at > 5000) return;
    looked.current = true;
    setSentTo(waiting.phone); setAgainAt(Date.now() + waiting.again_in * 1000); setStep('code');
  }, [waiting, step]);

  // The countdown is only shown; the server decides.
  useEffect(() => {
    const tick = () => setLeft(Math.max(0, Math.ceil((againAt - Date.now()) / 1000)));
    tick();
    if (againAt <= Date.now()) return;
    const timer = window.setInterval(tick, 1000);
    return () => window.clearInterval(timer);
  }, [againAt]);

  const finish = (number: string, isProved: boolean) => {
    if (userData) userData$.set(UserData.from(userData).copyWith({ usersPhone: number }));
    phoneChanged(isProved);
  };

  /** One at a time, and nothing is said once the page is gone. */
  const run = async (work: () => Promise<void>) => {
    if (working.current) return;
    working.current = true; setBusy(true); setSaid(null); setAgain(false);
    try { await work(); } catch (e) { console.error('[phone]', e); if (alive.current) setSaid({ what: 'failed' }); }
    finally { working.current = false; if (alive.current) setBusy(false); }
  };

  const send = (to: string) => run(async () => {
    const { data, error } = await supabaseBrowser.rpc('phone_code_send', { p_phone: to, p_locale: lang });
    if (error) throw error;
    const what = readSays(data?.status);
    if (what === 'proved') { finish(to, true); setSentTo(to); setStep('done'); return; }
    if (what !== 'sent') {
      // Asked again too soon for the same number: the boxes are where the code goes.
      if (what === 'soon') { setAgainAt(Date.now() + (Number(data.again_in) || 60) * 1000); if (to === sentTo) setStep('code'); }
      setSaid({ what }); return;
    }
    setAgain(step === 'code'); setSentTo(to); setAgainAt(Date.now() + (Number(data.again_in) || 60) * 1000); setCode(''); setStep('code');
  });

  const save = (to: string) => run(async () => {
    const { data, error } = await supabaseBrowser.rpc('update_user_phone', { p_phone: to, p_locale: lang });
    if (error || data?.status !== 'ProfileStatus.success') throw error ?? new Error(String(data?.error ?? data?.status));
    finish(to, false); setSentTo(to); setStep('done');
  });

  const type = (value: string) => {
    const next = value.replace(/\D/g, '').slice(0, PIN_LENGTH);
    setCode(next); if (next) { setSaid(null); setAgain(false); }
    if (next.length < PIN_LENGTH) return;
    void run(async () => {
      const { data, error } = await supabaseBrowser.rpc('phone_code_check', { p_code: next });
      if (error) { setCode(''); setTurn((n) => n + 1); throw error; }
      const what = readSays(data?.status);
      if (what === 'proved') { finish(String(data.phone ?? sentTo), true); setStep('done'); return; }
      setSaid({ what, n: Number(data?.left) || 0 }); setCode(''); setTurn((n) => n + 1);
    });
  };

  return {
    ready: !!userData && !!phone && !!country, failed: (failed && !phone), retry: () => { reload(); loadCountries(); },
    on, fixed: !!phone?.fixed, proved, step, country, countries: all, loadCountries, local, whole, unchanged: whole === mine, sentTo, left, code, turn, busy, said, again,
    pick: (c: PhoneCountry) => { setPicked(c); setTyped(''); setSaid(null); },
    write: (v: string) => { if (country) setTyped(localDigits(v, country)); setSaid(null); },
    go: () => { if (whole) void (on ? send(whole) : save(whole)); },
    resend: () => void send(sentTo), type,
    // The number the code went to is the one to correct, not the one on the account.
    change: () => { const c = countryOf(sentTo, all); if (c) { setPicked(c); setTyped(localDigits(sentTo, c)); } setCode(''); setSaid(null); setAgain(false); setStep('number'); },
  };
}
