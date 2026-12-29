'use client';

import { useCallback, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { ChoiceChips, TextInput } from '@academix-admin/forms';
import { useDemandState } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useOpen } from '@/lib/stacks/open-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { giftMade } from '@/lib/stacks/effects';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import PageLoading from '@/components/Skeleton/PageLoading';
import Steps, { type Step } from '@/components/Steps/Steps';
import GiftTicket from './gift-ticket';
import { naira } from './use-ad-dashboard';
import { useGifts } from './use-gifts';
import styles from './ads.module.css';
import gift from './gift.module.css';
import { useStepBack } from '@/hooks/useStepBack';

/**
 * Make a gift code, one question a screen (owner, 26 Dec 2026): how much each, for how many, then one last look at the ticket. Its words
 * and who may take it have good answers already and open from there. Short on coins? The top up opens inside this stack with the amount
 * needed, and coming back reads the wallet again. What was typed is kept until it is made.
 */
type Draft = { at: number; unit: string; people: string; code: string; message: string; days: number; minAge: number; myCountry: boolean };
const EMPTY: Draft = { at: 0, unit: '', people: '', code: '', message: '', days: 7, minAge: 0, myCountry: false };
const UNITS = [50, 100, 200, 500, 1000], PEOPLE = [1, 5, 10, 30, 100];
const STEP = { code: 2 };
const keepFocus = (e: React.MouseEvent) => e.preventDefault(); // a tap just under a focused field loses its click on phones
const digits = (v: string) => v.replace(/[^0-9]/g, '');

export default function GiftMake() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const { add: canAdd } = useOpen();
  const nav = useNav();
  nav.title(t('gift_new'));
  const { data, failed, reload } = useGifts();
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  const me = userData?.usersId ?? 'none';
  const [d, , setD] = useDemandState<Draft>(EMPTY, { key: `gift-draft:${me}`, scope: 'secondary_flow', deps: [me] });
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [taken, setTaken] = useState<string | null>(null);
  const put = useCallback((patch: Partial<Draft>) => { setD((was) => ({ ...was, ...patch })); setProblem(null); }, [setD]);

  const min = data?.min_unit ?? 50, max = data?.max_claims ?? 1000, wallet = data?.wallet ?? 0;
  const unit = Number(d.unit) || 0, people = Number(d.people) || 0, total = unit * people, shortBy = Math.max(0, Math.ceil(total - wallet));
  const codeFine = !d.code || (d.code.length >= 5 && d.code !== taken), codeProblem = t(d.code && d.code === taken ? 'gift_code_taken' : 'gift_bad_code');

  const make = async () => {
    if (busy) return;
    setBusy(true); setProblem(null);
    const message = d.message.trim() || null;
    const { data: r } = await supabaseBrowser.rpc('gift_create', { p: { unit, claims: people, code: d.code || null, message, days: d.days, min_age: d.minAge, my_country: d.myCountry } });
    setBusy(false);
    if (r?.status === 'Gift.created') {
      giftMade({ gift_id: String(r.gift_id), code: r.code, message, unit, max_claims: people, min_age: d.minAge, my_country: d.myCountry, days: d.days, total: Number(r.total) || total });
      setD(EMPTY);
      void nav.pop(); // its page is underneath, with this one first
      return;
    }
    if (r?.status === 'Gift.code_taken') { setTaken(d.code); setProblem(t('gift_code_taken')); return; }
    if (r?.status === 'Gift.short') reload();
    const key = String(r?.status ?? '').replace('Gift.', 'gift_');
    setProblem(t(['gift_unit_too_small', 'gift_bad_claims', 'gift_bad_code'].includes(key) ? key : 'gift_failed', { min: naira(min, lang), max: max.toLocaleString(lang) }));
  };

  const chip = { root: styles.chipsRoot, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn }, bare = { ...chip, root: `${styles.chipsRoot} ${gift.quietLegend}` };
  const age = d.minAge ? `${d.minAge}+` : t('ads_age_all');
  const steps: Step[] = [
    { id: 'unit', name: t('gift_s_unit'), title: t('gift_q_unit'), note: t('gift_n_unit'), ready: unit >= min, problem: t('gift_unit_too_small', { min: naira(min, lang) }), summary: naira(unit, lang),
      body: <div className={styles.section}>
        <ChoiceChips<number> label={t('gift_q_unit')} options={UNITS.filter((n) => n >= min).map((n) => ({ value: n, label: naira(n, lang) }))} value={UNITS.includes(unit) ? unit : null} onChange={(n) => put({ unit: String(n) })} classNames={bare} />
        <TextInput id="gift-unit" name="gift-unit" label={t('ads_own_amount')} hint={t('gift_unit_hint', { min: naira(min, lang) })} value={d.unit} onChange={(v) => put({ unit: digits(v) })} inputMode="numeric" maxLength={7}
          classNames={authFieldClasses(d.unit && unit < min ? 'error' : 'default')} />
      </div> },
    { id: 'people', name: t('gift_s_people'), title: t('gift_q_people'), note: t('gift_n_people'), ready: people >= 1 && people <= max && shortBy === 0, said: people >= 1 && people <= max && shortBy > 0,
      problem: people >= 1 && people <= max ? t('gift_short', { amount: naira(shortBy, lang) }) : t('gift_bad_claims', { max: max.toLocaleString(lang) }), summary: people.toLocaleString(lang),
      body: <div className={styles.section}>
        <ChoiceChips<number> label={t('gift_q_people')} options={PEOPLE.filter((n) => n <= max).map((n) => ({ value: n, label: n.toLocaleString(lang) }))} value={PEOPLE.includes(people) ? people : null} onChange={(n) => put({ people: String(n) })} classNames={bare} />
        <TextInput id="gift-people" name="gift-people" label={t('gift_own_number')} hint={t('gift_claims_hint', { max: max.toLocaleString(lang) })} value={d.people} onChange={(v) => put({ people: digits(v) })} inputMode="numeric" maxLength={4}
          classNames={authFieldClasses(people > max ? 'error' : 'default')} />
        <div className={styles.reach}>
          <small>{t('gift_you_pay')}</small>
          <b>{total.toLocaleString(lang)}</b><span>{t('vtx_coins')}</span>
          <small>{t('gift_wallet', { wallet: naira(wallet, lang) })}</small>
        </div>
        {shortBy > 0 && (
          <div className={styles.short}>
            <p>{t('ads_short', { amount: naira(shortBy, lang) })}{!canAdd && ` ${t('ads_add_soon')}`}</p>
            {canAdd && <button type="button" className={styles.inline} onMouseDown={keepFocus} onClick={() => void nav.push('top_up_page', { amount: shortBy })}>{t('ads_top_up', { amount: naira(shortBy, lang) })}</button>}
          </div>
        )}
      </div> },
    { id: 'words', name: t('gift_s_code'), title: t('gift_q_code'), note: t('gift_n_code'), optional: true, ready: codeFine, problem: codeProblem, summary: d.code || t('gift_code_auto'),
      body: <div className={styles.section}>
        <TextInput id="gift-code" name="gift-code" label={t('gift_code')} hint={t('gift_code_hint')} value={d.code} onChange={(v) => put({ code: v.toUpperCase().replace(/[^A-Z0-9]/g, '') })} maxLength={20} classNames={authFieldClasses(d.code && d.code === taken ? 'error' : 'default')} />
        <TextInput id="gift-message" name="gift-message" label={t('gift_message')} hint={t('gift_message_hint')} value={d.message} onChange={(v) => put({ message: v })} maxLength={140} classNames={authFieldClasses('default')} />
      </div> },
    { id: 'who', name: t('gift_s_who'), title: t('gift_q_who'), optional: true, ready: true, summary: [age, t(`gift_d${d.days}`), d.myCountry ? t('gift_my_country').toLowerCase() : null].filter(Boolean).join(', '),
      body: <div className={styles.section}>
        <ChoiceChips<number> label={t('gift_days')} options={[1, 7, 30].map((n) => ({ value: n, label: t(`gift_d${n}`) }))} value={d.days} onChange={(n) => put({ days: n })} classNames={chip} />
        <ChoiceChips<number> label={t('gift_age')} options={[0, 13, 16, 18].map((n) => ({ value: n, label: n ? `${n}+` : t('ads_age_all') }))} value={d.minAge} onChange={(n) => put({ minAge: n })} classNames={chip} />
        <label className={styles.switchRow}>
          <span className={styles.switchWords}><b>{t('gift_my_country')}</b></span>
          <input type="checkbox" role="switch" className={styles.switch} checked={d.myCountry} onChange={(e) => put({ myCountry: e.target.checked })} />
        </label>
      </div> },
  ];

  const back = useStepBack(d.at > 0 ? d.at : null, () => { if (d.at > steps.length - 1) put({ at: 1 }); else if (d.at >= STEP.code) put({ at: steps.length }); else if (d.at > 0) put({ at: d.at - 1 }); else void nav.pop(); });
  return (
    <Scaffold appBar={<Header title={t('gift_new')} theme={theme} onBack={back} position="static" />}>
      {!data ? <div className={styles.page}>{failed ? <p className={styles.problem}>{t('cf_load_failed')}</p> : <PageLoading card />}</div> : (
        <Steps steps={steps} at={d.at} onAt={(at) => put({ at })} error={problem} lastTitle={t('gift_l_title')} lastNote={t('gift_l_note')} finishing={busy}
          finish={{ label: t('gift_pay', { amount: naira(total, lang) }), run: () => void make() }}
          preview={<GiftTicket code={d.code} unit={unit || min} message={d.message.trim()} people={people || 1} live />} />
      )}
    </Scaffold>
  );
}
