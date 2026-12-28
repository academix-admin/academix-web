'use client';

// The medal case (owner, 28 Dec 2026; _missions_01_goals): each thing people do, in bronze, silver, gold and diamond.
// The page before it is in _unused/academix-web/missions-v1/.
import { useState } from 'react';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import DialogCancel from '@/components/DialogCancel';
import ErrorView from '@/components/ErrorView/ErrorView';
import { StarIcon } from '@/components/Icons/Icons';
import Medal from '@/components/Medal/Medal';
import { PageSkeleton } from '@/components/Skeleton/Skeleton';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useWaitedTooLong } from '@/hooks/use-component-state';
import { fullness, isDone, isReady, nextStep, ofKind, waiting, type Goal } from '@/lib/goals/goal-rules';
import { useGoals } from '@/lib/stacks/goals-stack';
import CreditGoals from '../goals/credit-goals';
import { useGo } from '../goals/goal-row';
import LeadCard from '../goals/lead-card';
import styles from '../goals/goals.module.css';

const TIERS = ['gl_bronze', 'gl_silver', 'gl_gold', 'gl_diamond'];

export default function AchievementsPage() {
  const { theme } = useTheme(), { t, lang } = useLanguage(), nav = useNav(), go = useGo();
  nav.title(t('achievements_text'));
  const { goals, failed, reload, retry, collect } = useGoals(lang), [turn, setTurn] = useState(0), slow = useWaitedTooLong(!goals && !failed, turn);
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  const [sheetId, sheet, sheetOpen] = useBottomController(), [key, setKey] = useState('');
  const medals = goals ? ofKind(goals, 'badge') : [], n = (x: number) => x.toLocaleString(lang);
  const at = medals.find((g) => g.key === key), won = medals.reduce((a, g) => a + g.got, 0), all = medals.reduce((a, g) => a + g.steps.length, 0);
  const name = (g: Goal) => g.title ?? t('gl_secret');
  const under = (g: Goal) => (isReady(g) ? t('gl_take', { n: n(waiting(g)) }) : g.secret ? t('gl_secret_line') : isDone(g) ? t('gl_diamond') : t('ms_progress', { done: n(Math.min(g.have, nextStep(g))), total: n(nextStep(g)) }));
  return (
    <Scaffold appBar={<Header title={t('achievements_text')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {goals ? (
          <>
            <div className={styles.side}><LeadCard held={goals} scene="music" line={t('gl_medals_of', { n: String(won), total: String(all) })} onCollect={() => collect()} /></div>
            <section className={`${styles.section} ${styles.case}`} aria-labelledby="gl-medals">
              <div className={styles.top}><h2 id="gl-medals">{t('gl_medals')}</h2></div>
              <ul className={styles.medals}>
                {medals.map((g) => (
                  <li key={g.key}>
                    <button type="button" data-ready={isReady(g) || undefined} onClick={() => { setKey(g.key); sheet.open(); }}>
                      <Medal picture={g.picture} tier={g.got} full={fullness(g)} shine={isReady(g)} />
                      <b>{name(g)}</b><small>{under(g)}</small>
                    </button>
                  </li>
                ))}
              </ul>
            </section>
            <div className={styles.side}><CreditGoals kind="achievements" /></div>
          </>
        ) : failed || slow ? <ErrorView text={t(failed ? 'error_occurred' : 'taking_long')} buttonText={t('try_again')} onButtonClick={() => { setTurn((x) => x + 1); retry(); }} /> : <PageSkeleton label={t('loading')} rows={5} />}
      </div>
      <BottomViewer historyRoute="medal" id={sheetId} isOpen={sheetOpen} onClose={sheet.close} ariaLabel={at ? name(at) : t('gl_medals')} closeThreshold={0.2} zIndex={1000}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }} layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '520px' }}>
        {at && (
          <div className={styles.sheet}>
            <Medal picture={at.picture} tier={at.got} full={fullness(at)} size={128} shine={isReady(at)} />
            <h2>{name(at)}</h2>
            <p>{at.secret ? t('gl_secret_how') : `${at.line}: ${n(at.have)}`}</p>
            {!at.secret && (
              <ol className={styles.tiers}>
                {at.steps.map((s, i) => (
                  <li key={s} data-won={i < at.got || undefined}>
                    <Medal picture={at.picture} tier={i < at.reached ? i + 1 : 0} size={52} /><b>{n(s)}</b><small>{t(TIERS[i])}</small><span><StarIcon />{n(at.stars[i])}</span>
                  </li>
                ))}
              </ol>
            )}
            {isReady(at) ? <button type="button" onClick={() => void collect(at.key)}>{t('gl_take_all', { n: n(waiting(at)) })}</button>
              : !at.secret && !isDone(at) && go(at.go) && <button type="button" onClick={() => { sheet.close(); go(at.go)?.(); }}>{t(`gl_go_${at.go}`)}</button>}
          </div>
        )}
      </BottomViewer>
    </Scaffold>
  );
}
