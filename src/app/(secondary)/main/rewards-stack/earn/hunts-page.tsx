'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import FeedScene from '@/components/FeedScene/FeedScene';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { Skeleton, SkeletonList } from '@/components/Skeleton/Skeleton';
import { CheckIcon } from '@/components/Icons/Icons';
import { useWaitedTooLong } from '@/hooks/use-component-state';
import bright from '@/styles/bright.module.css';
import styles from './hunts.module.css';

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

  const [turn, setTurn] = useState(0);   // each Try again gets its own 12 seconds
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

  const failed = state === 'failed', tooLong = useWaitedTooLong(state === null, turn);
  const until = (at: string) => new Date(at).toLocaleString(lang, { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });

  return (
    <Scaffold appBar={<Header title={t('earn_hunts')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <section className={`${bright.green} ${styles.lead}`}>
          <div className={styles.scene}><FeedScene scene="world" live still /></div>
          <div className={styles.in}>
            <h2>{t('hunt_title')}</h2>
            <p>{t('hunt_how')}</p>
            <form className={styles.box} onSubmit={(e) => { e.preventDefault(); void check(); }}>
              <input id="hunt-code" name="hunt-code" aria-label={t('earn_hunt_code')} placeholder={t('earn_hunt_code')} value={code} maxLength={40} autoCapitalize="characters" autoComplete="off" spellCheck={false}
                onChange={(e) => { setCode(e.target.value.toUpperCase()); setMessage(null); }} />
              <button type="submit" disabled={busy || !code.trim()}>{busy ? t('earn_hunt_checking') : t('earn_hunt_check')}</button>
            </form>
            {message && <p className={message.good ? styles.won : styles.not} role="status">{message.text}</p>}
          </div>
        </section>

        <div className={styles.hunts}>
          {state === null && !tooLong && <Skeleton label={t('loading')}><SkeletonList rows={4} /></Skeleton>}
          {(failed || (state === null && tooLong)) && (
            <div className={styles.none} role="alert"><h3>{t(failed ? 'cf_load_failed' : 'taking_long')}</h3><button type="button" onClick={() => { setTurn((n) => n + 1); reload(); }}>{t('try_again')}</button></div>
          )}
          {hunts?.length === 0 && (
            <div className={styles.none}><h3>{t('hunt_none')}</h3><p>{t('hunt_none_body')}</p><button type="button" onClick={() => void nav.push('watch_earn')}>{t('earn_watch')}</button></div>
          )}
          {hunts?.map((h) => (
            <section key={h.hunt_id} aria-labelledby={`hunt-${h.hunt_id}`}>
              <div className={styles.head}>
                <h3 id={`hunt-${h.hunt_id}`}>{h.title}</h3>
                {h.open && h.ends_at && <span className={styles.ends}>{t('earn_hunt_ends', { date: until(h.ends_at) })}</span>}
              </div>
              {h.sponsor && <p className={styles.by}>{t('earn_hunt_by', { name: h.sponsor })}</p>}
              {h.description && <p className={styles.body}>{h.description}</p>}
              <p className={styles.far}>
                <span className={styles.dots} aria-hidden="true">{Array.from({ length: h.total }, (_, i) => <i key={i} className={i < h.found ? styles.got : undefined} />)}</span>
                {t('earn_hunt_found', { n: String(h.found), total: String(h.total) })}
              </p>
              <ul className={styles.hints}>
                {(h.codes ?? []).map((c, i) => (
                  <li key={i} className={c.found ? styles.found : c.left === 0 ? styles.gone : undefined}>
                    <span className={styles.prize}>{c.found ? <CheckIcon size={20} aria-hidden="true" /> : <><CurrencySymbol size={15} />{c.reward}</>}</span>
                    <span className={styles.words}>{c.hint}{(c.found || c.left === 0) && <small>{t(c.found ? 'hunt_yours' : 'hunt_gone', { n: String(c.reward) })}</small>}</span>
                  </li>
                ))}
              </ul>
              {!h.open && <p className={styles.by}>{t('earn_hunt_closed')}</p>}
            </section>
          ))}
        </div>
      </div>
    </Scaffold>
  );
}
