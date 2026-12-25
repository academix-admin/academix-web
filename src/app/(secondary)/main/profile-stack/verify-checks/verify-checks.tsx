'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, useNavTitle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { Avatar } from '@academix-admin/avatar';
import { useToast } from '@academix-admin/toast';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import PageLoading from '@/components/Skeleton/PageLoading';
import Seal from '@/components/Seal/Seal';
import { CAC_SEARCH, REASONS, verifyService, type VerifyItem, type VerifyReason } from '@/lib/verify/verify-service';
import styles from '../question-bank/question-bank.module.css';

/** Verification checks (administrators, Part XI): one person at a time. Their page, their code, their name; then Verify, or Decline with why. */
type State = { items: VerifyItem[]; waiting: number; status: 'loading' | 'ready' | 'denied' | 'failed' };
const KEY = 'verify-checks', SCOPE = 'secondary_flow';

export default function VerifyChecks() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  const toast = useToast();
  useNavTitle(t('vc_title'));
  const [state, demand, set] = useDemandState<State>({ items: [], waiting: 0, status: 'loading' }, { key: KEY, scope: SCOPE, persist: false });
  const [why, setWhy] = useState(false);
  const [busy, setBusy] = useState(false);
  const load = useCallback(() => {
    StateStack.core.resetDemand(SCOPE, KEY);
    demand(async ({ get, set: put }) => {
      put({ ...get(), items: [], status: 'loading' });
      const r = await verifyService.queue();
      put(r.ok ? { items: r.data.items, waiting: r.data.waiting, status: 'ready' } : { ...get(), status: r.error === 'Verify.not_allowed' ? 'denied' : 'failed' });
    });
  }, [demand]);
  useEffect(() => { load(); }, [load]);

  const item = state.items[0];
  const decide = async (ok: boolean, reason: VerifyReason | null = null) => {
    if (!item || busy) return;
    setBusy(true); const r = await verifyService.decide(item.id, ok, reason); setBusy(false);
    if (!r.ok && r.error !== 'Verify.gone') { toast.show({ id: 'vc', tone: 'error', message: t('fd_not_saved') }); return; }
    setWhy(false);
    if (state.items.length === 1) load(); else set((s) => ({ ...s, items: s.items.slice(1), waiting: Math.max(0, s.waiting - 1) }));
  };

  return (
    <Scaffold appBar={<Header title={t('vc_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {state.status === 'loading' ? <PageLoading card onRetry={load} />
          : state.status === 'denied' ? <p className={styles.state}>{t('pc_denied')}</p>
          : state.status === 'failed' ? <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={load}>{t('try_again')}</button></div>
          : !item ? <p className={styles.state}>{t('vc_none')}</p> : (
            <>
              <p className={styles.meta}>{t('vc_waiting', { n: String(state.waiting) })}</p>
              <article className={styles.card} key={item.id}>
                <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
                  <Avatar src={item.image} name={item.name} size={56} alt="" />
                  <div className={styles.who}>
                    <h2 className={styles.question}>{item.name}</h2>
                    <span className={styles.sub}>{[item.username, t(item.followers === 1 ? 'hp_followers_one' : 'hp_followers', { n: String(item.followers) }), t(item.quizzes === 1 ? 'fd_quiz' : 'fd_n_quizzes', { n: String(item.quizzes) })].join(' · ')}</span>
                  </div>
                </div>
                <p className={styles.meta} style={{ display: 'flex', alignItems: 'center', gap: 6 }}><Seal kind={item.kind} />{t(item.kind === 'person' ? 'vc_as_person' : 'vc_as_business')}</p>
                {item.declined > 0 && <p className={styles.meta}><span className={`${styles.chip} ${styles.chipWarn}`}>{t('vc_declined_before', { n: String(item.declined) })}</span></p>}
                <ul className={styles.opts}>
                  <li className={styles.opt}><span className={styles.who}><b>{item.code}</b><span className={styles.sub}>{t('vc_step_page')}</span></span></li>
                  {item.number && <li className={styles.opt}><span className={styles.who}><b>{item.number}</b><span className={styles.sub}>{t('vc_step_number')}</span></span></li>}
                </ul>
                {/* noreferrer: the page being checked must not learn who is looking, or reach back into this one. */}
                <p className={styles.expl} style={{ overflowWrap: 'anywhere' }}><a href={item.link} target="_blank" rel="noopener noreferrer nofollow">{item.link}</a></p>
                {item.number && <p className={styles.expl}><a href={CAC_SEARCH} target="_blank" rel="noopener noreferrer">{t('vc_cac')}</a></p>}
                {item.mine ? <p className={styles.banner}>{t('vc_mine')}</p> : why ? (
                  <>
                    <p className={styles.meta}>{t('vc_why')}</p>
                    <div className={styles.actions} style={{ justifyContent: 'flex-start' }}>
                      {REASONS.filter((x) => x !== 'number' || item.kind === 'business').map((x) => <button key={x} type="button" className={styles.quiet} disabled={busy} onClick={() => void decide(false, x)}>{t(`vc_r_${x}`)}</button>)}
                    </div>
                  </>
                ) : (
                  <div className={styles.actions}>
                    <button type="button" className={styles.reject} disabled={busy} onClick={() => setWhy(true)}>{t('vc_no')}</button>
                    <button type="button" className={styles.primary} disabled={busy} onClick={() => void decide(true)}>{t('vc_yes')}</button>
                  </div>
                )}
              </article>
            </>
          )}
      </div>
    </Scaffold>
  );
}
