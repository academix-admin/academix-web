'use client';

import { useCallback, useEffect, useState } from 'react';
import { useToast } from '@academix-admin/toast';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import PageLoading from '@/components/Skeleton/PageLoading';
import FeedScene from '@/components/FeedScene/FeedScene';
import Seal from '@/components/Seal/Seal';
import { feedService, type FeedAskedItem } from '@/lib/feed/feed-service';
import styles from '../question-bank/question-bank.module.css';

/** Quizzes whose makers asked for the shield: the whole quiz with its answers, then Good (it carries the shield) or No (it stays, without). */
type State = { items: FeedAskedItem[]; status: 'loading' | 'ready' | 'denied' | 'failed' };
const KEY = 'feed-asked', SCOPE = 'secondary_flow';

export default function FeedAsked() {
  const { t } = useLanguage();
  const toast = useToast();
  const [state, demand, set] = useDemandState<State>({ items: [], status: 'loading' }, { key: KEY, scope: SCOPE, persist: false });
  const [busy, setBusy] = useState(false);
  const load = useCallback(() => {
    StateStack.core.resetDemand(SCOPE, KEY);
    demand(async ({ set: put }) => {
      put({ items: [], status: 'loading' });
      const r = await feedService.askQueue();
      put(r.ok ? { items: r.data.items, status: 'ready' } : { items: [], status: r.error === 'Feed.not_allowed' ? 'denied' : 'failed' });
    });
  }, [demand]);
  useEffect(() => { load(); }, [load]);

  const item = state.items[0];
  const decide = async (good: boolean) => {
    if (!item || busy) return;
    setBusy(true); const r = await feedService.askDecide(item.id, good); setBusy(false);
    if (!r.ok && r.error !== 'Feed.gone') { toast.show({ id: 'fd-ask', tone: 'error', message: t('fd_not_saved') }); return; }
    if (state.items.length === 1) load(); else set((s) => ({ ...s, items: s.items.slice(1) }));
  };

  if (state.status === 'loading') return <PageLoading card onRetry={load} />;
  if (state.status === 'denied') return <p className={styles.state}>{t('pc_denied')}</p>;
  if (state.status === 'failed') return <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={load}>{t('try_again')}</button></div>;
  if (!item) return <p className={styles.state}>{t('fd_check_empty')}</p>;
  return (
    <article className={styles.card} key={item.id}>
      <div style={{ height: 120, borderRadius: 14, overflow: 'hidden' }}><FeedScene scene={item.scene} still /></div>
      <h2 className={styles.question}>{item.title}</h2>
      <p className={styles.meta} style={{ display: 'flex', alignItems: 'center', gap: 6 }}>{item.username}<Seal kind={item.seal} /></p>
      {item.questions.map((q, n) => (
        <section key={n} className={styles.group}>
          <h3 className={styles.h2}>{n + 1}. {q.body}</h3>
          <ul className={styles.opts}>
            {q.options.map((o, i) => <li key={i} className={o.correct ? styles.optRight : styles.opt}><span className={styles.letter}>{'ABCD'[i]}</span>{o.text}{o.correct && <span className={styles.rightTag}>{t('fd_is_right')}</span>}</li>)}
          </ul>
          {q.note && <p className={styles.expl}>{q.note}</p>}
        </section>
      ))}
      <div className={styles.actions}>
        <button type="button" className={styles.reject} disabled={busy} onClick={() => void decide(false)}>{t('fd_check_no')}</button>
        <button type="button" className={styles.primary} disabled={busy} onClick={() => void decide(true)}>{t('fd_check_good')}</button>
      </div>
    </article>
  );
}
