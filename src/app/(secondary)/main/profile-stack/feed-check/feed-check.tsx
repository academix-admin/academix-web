'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, useNavTitle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { ChoiceChips } from '@academix-admin/forms';
import FeedAsked from './feed-asked';
import ads from '../../shared/ads/ads.module.css';
import { useToast } from '@academix-admin/toast';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import PageLoading from '@/components/Skeleton/PageLoading';
import FeedScene from '@/components/FeedScene/FeedScene';
import { feedService, type FeedCheckItem } from '@/lib/feed/feed-service';
import styles from '../question-bank/question-bank.module.css';

/**
 * Checking drafted questions for the free feed (Part XI): one at a time, Good or No. Five good ones in a subject go out as a quiz
 * by Academix, with the shield. A question seen here can never become a paid one (the server refuses it).
 */
type State = { items: FeedCheckItem[]; live: number; ready: boolean; status: 'loading' | 'ready' | 'denied' | 'failed' };
const KEY = 'feed-check', SCOPE = 'secondary_flow';

export default function FeedCheck() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  const toast = useToast();
  useNavTitle(t('fd_check_title'));
  const [state, demand, set] = useDemandState<State>({ items: [], live: 0, ready: true, status: 'loading' }, { key: KEY, scope: SCOPE, persist: false });
  const [done, setDone] = useState(0);
  const [busy, setBusy] = useState(false);
  const [tab, setTab] = useState<'drafts' | 'asked'>('drafts');
  const load = useCallback(() => {
    StateStack.core.resetDemand(SCOPE, KEY);
    demand(async ({ get, set: put }) => {
      put({ ...get(), items: [], status: 'loading' });
      const r = await feedService.checkQueue();
      put(r.ok
        ? { items: r.data.items, live: Object.values(r.data.live).reduce((a, b) => a + b, 0), ready: r.data.ready, status: 'ready' }
        : { ...get(), status: r.error === 'Feed.not_allowed' ? 'denied' : 'failed' });
    });
  }, [demand]);
  useEffect(() => { load(); }, [load]);

  const item = state.items[0];
  const decide = async (good: boolean) => {
    if (!item || busy) return;
    setBusy(true);
    const r = await feedService.checkDecide(item.id, good);
    setBusy(false);
    if (!r.ok && r.error !== 'Feed.gone') { toast.show({ id: 'fd-check', tone: 'error', message: t('fd_not_saved') }); return; }
    if (r.ok) setDone((n) => n + 1);
    if (r.ok && r.data.posted) toast.show({ id: 'fd-check', tone: 'success', message: t('fd_check_posted', { subject: item.subject }) });
    if (state.items.length === 1) load();
    else set((s) => ({ ...s, items: s.items.slice(1), live: s.live + (r.ok && r.data.posted ? 1 : 0) }));
  };

  return (
    <Scaffold appBar={<Header title={t('fd_check_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <ChoiceChips<'drafts' | 'asked'> aria-label={t('fd_check_title')} options={[{ value: 'drafts', label: t('fd_check_drafts') }, { value: 'asked', label: t('fd_check_asked') }]} value={tab} onChange={setTab}
          classNames={{ root: ads.chipsRoot, group: ads.chips, chip: ads.chip, chipSelected: ads.chipOn }} />
        {tab === 'asked' ? <FeedAsked /> : state.status === 'loading' ? <PageLoading card onRetry={load} />
          : state.status === 'denied' ? <p className={styles.state}>{t('pc_denied')}</p>
          : state.status === 'failed' ? <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={load}>{t('try_again')}</button></div>
          : (
            <>
              <section className={styles.hero}>
                <p className={styles.big}>{done}</p>
                <div className={styles.heroWords}><p className={styles.heroLabel}>{t('fd_check_done')}</p><p className={styles.sub}>{t('fd_check_live', { n: String(state.live) })}</p></div>
              </section>
              {!state.ready ? <p className={styles.state}>{t('fd_check_no_account')}</p>
                : !item ? <p className={styles.state}>{t('fd_check_empty')}</p>
                : (
                  <article className={styles.card} key={item.id}>
                    <div style={{ height: 120, borderRadius: 14, overflow: 'hidden' }}><FeedScene scene={item.topic} still /></div>
                    <p className={styles.meta}>{item.subject}</p>
                    <h2 className={styles.question}>{item.question}</h2>
                    <ul className={styles.opts}>
                      {item.options.map((o, i) => (
                        <li key={i} className={o.correct ? styles.optRight : styles.opt}><span className={styles.letter}>{'ABCD'[i]}</span>{o.text}{o.correct && <span className={styles.rightTag}>{t('fd_is_right')}</span>}</li>
                      ))}
                    </ul>
                    {item.note && <p className={styles.expl}>{item.note}</p>}
                    <div className={styles.actions}>
                      <button type="button" className={styles.reject} disabled={busy} onClick={() => void decide(false)}>{t('fd_check_no')}</button>
                      <button type="button" className={styles.primary} disabled={busy} onClick={() => void decide(true)}>{t('fd_check_good')}</button>
                    </div>
                  </article>
                )}
            </>
          )}
      </div>
    </Scaffold>
  );
}
