'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import styles from './earn.module.css';

/**
 * Hunts (_earn_01): live hunts a sponsor or Academix paid for. Each has codes hidden in posts, pages and partner content,
 * with a hint for each; typing a code you found wins its play credit once. One code box for every hunt.
 */

type HuntCode = { hint: string; reward: number; found: boolean; left: number };
type Hunt = { hunt_id: string; title: string; description: string | null; sponsor: string | null; ends_at: string | null; open: boolean;
  codes: HuntCode[] | null; found: number; total: number };
type Loaded = { hunts: Hunt[] } | 'failed' | null;
const KEY = 'hunts-list';

export default function HuntsPage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('earn_hunts'));
  const [state, demand] = useDemandState<Loaded>(null, { key: KEY, scope: 'secondary_flow' });
  const load = useCallback(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('hunt_list');
      if (error || data?.status !== 'Hunt.ok') { set('failed'); return; }
      set({ hunts: (data.hunts ?? []) as Hunt[] });
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', KEY); load(); }, [load]);
  useEffect(() => { load(); }, [load]);
  usePageLifecycle(nav, { onResume: reload }, [reload]);

  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ text: string; good: boolean } | null>(null);

  const check = async () => {
    const c = code.trim();
    if (!c || busy) return;
    setBusy(true); setMessage(null);
    const { data, error } = await supabaseBrowser.rpc('hunt_claim', { p_code: c });
    setBusy(false);
    const s = error ? 'Hunt.error' : String(data?.status ?? 'Hunt.error');
    setMessage({ text: t(s === 'Hunt.found' ? 'earn_hunt_found_claim' : `earn_hunt_${s.replace('Hunt.', '')}`, { reward: String(data?.reward ?? ''), hunt: String(data?.hunt ?? ''), n: String(data?.tries_left ?? '') }), good: s === 'Hunt.found' });
    if (s === 'Hunt.found') { setCode(''); reload(); }
  };

  const hunts = state && typeof state === 'object' ? state.hunts : null;

  return (
    <Scaffold appBar={<Header title={t('earn_hunts')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <p className={styles.lead}>{t('earn_hunts_lead')}</p>
        <form onSubmit={(e) => { e.preventDefault(); void check(); }}>
          <TextInput id="hunt-code" name="hunt-code" label={t('earn_hunt_code')} value={code} onChange={(v) => setCode(v.toUpperCase())} maxLength={40}
            classNames={authFieldClasses('default')}
            suffix={<button type="submit" className={styles.inline} disabled={busy || !code.trim()}>{busy ? t('earn_hunt_checking') : t('earn_hunt_check')}</button>} />
        </form>
        {message && <p className={message.good ? styles.good : styles.note} role="status">{message.text}</p>}

        {state === null && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'failed' && <p className={styles.note}>{t('cf_load_failed')}</p>}
        {hunts && hunts.length === 0 && <p className={styles.note}>{t('earn_hunts_none')}</p>}
        {hunts?.map((h) => (
          <section key={h.hunt_id} className={styles.hunt} aria-labelledby={`hunt-${h.hunt_id}`}>
            <div className={styles.huntHead}>
              <h2 id={`hunt-${h.hunt_id}`} className={styles.h}>{h.title}</h2>
              <span className={styles.count}>{t('earn_hunt_found', { n: String(h.found), total: String(h.total) })}</span>
            </div>
            {h.sponsor && <p className={styles.by}>{t('earn_hunt_by', { name: h.sponsor })}</p>}
            {h.description && <p className={styles.body}>{h.description}</p>}
            <ul className={styles.hints}>
              {(h.codes ?? []).map((c, i) => (
                <li key={i} className={`${styles.hint} ${c.found || c.left === 0 ? styles.done : ''}`}>
                  <b>{c.reward}</b>
                  <span>{c.hint}{c.found ? ` · ${t('earn_hunt_yours')}` : c.left === 0 ? ` · ${t('earn_hunt_gone')}` : ''}</span>
                </li>
              ))}
            </ul>
            <p className={styles.meta}>
              {!h.open ? t('earn_hunt_closed') : h.ends_at ? t('earn_hunt_ends', { date: new Date(h.ends_at).toLocaleString(lang, { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) }) : ''}
            </p>
          </section>
        ))}
      </div>
    </Scaffold>
  );
}
