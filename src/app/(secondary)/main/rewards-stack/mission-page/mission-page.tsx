'use client';

// Missions like a real game (owner, 28 Dec 2026; _missions_01_goals): today, this week, first steps, then the ones that pay play credit.
// The page before it is in _unused/academix-web/missions-v1/.
import { useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import ErrorView from '@/components/ErrorView/ErrorView';
import { PageSkeleton } from '@/components/Skeleton/Skeleton';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useWaitedTooLong } from '@/hooks/use-component-state';
import { isReady, left, ofKind } from '@/lib/goals/goal-rules';
import { useGoals } from '@/lib/stacks/goals-stack';
import CreditGoals from '../goals/credit-goals';
import GoalRow from '../goals/goal-row';
import LeadCard from '../goals/lead-card';
import styles from '../goals/goals.module.css';

export default function MissionPage() {
  const { theme } = useTheme(), { t, lang } = useLanguage(), nav = useNav();
  nav.title(t('missions_text'));
  const { goals, failed, reload, retry, collect } = useGoals(lang);
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  const [now, setNow] = useState(() => Date.now()), [turn, setTurn] = useState(0), slow = useWaitedTooLong(!goals && !failed, turn);
  // Only the words "in 5 hours" move: the page's own clock, nothing is asked.
  useEffect(() => { const id = setInterval(() => setNow(Date.now()), 30_000); return () => clearInterval(id); }, []);
  // Midnight with the page open: today's three are new ones.
  useEffect(() => { if (goals && now >= Date.parse(goals.dayEnds)) reload(); }, [now, goals, reload]);
  const ends = (at: string) => { const x = left(at, now); return t(`gl_new_${x.unit}${x.n === 1 ? '' : 's'}`, { n: String(x.n) }); };
  const part = (kind: 'day' | 'week' | 'start', title: string, note?: string) => {
    const list = goals ? ofKind(goals, kind) : [];
    return list.length > 0 && (
      <section className={styles.section} aria-labelledby={`gl-${kind}`}>
        <div className={styles.top}><h2 id={`gl-${kind}`}>{title}</h2>{note && <span>{note}</span>}</div>
        <ul className={styles.list}>{list.map((g) => <GoalRow key={g.key} goal={g} onCollect={(k) => void collect(k)} />)}</ul>
      </section>
    );
  };
  const ready = goals?.goals.filter((g) => g.kind !== 'badge' && isReady(g)).length ?? 0;
  return (
    <Scaffold appBar={<Header title={t('missions_text')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {goals ? (
          <>
            <div className={styles.side}>
              <LeadCard held={goals} scene="trophy" line={ready ? t(ready === 1 ? 'gl_ready_one' : 'gl_ready', { n: String(ready) }) : ends(goals.dayEnds)} onCollect={() => collect()} />
              {part('day', t('gl_today'), ends(goals.dayEnds))}
            </div>
            <div className={styles.side}>{part('start', t('gl_first'))}{part('week', t('gl_week'), ends(goals.weekEnds))}<CreditGoals kind="mission" /></div>
          </>
        ) : failed || slow ? <ErrorView text={t(failed ? 'error_occurred' : 'taking_long')} buttonText={t('try_again')} onButtonClick={() => { setTurn((x) => x + 1); retry(); }} /> : <PageSkeleton label={t('loading')} rows={5} />}
      </div>
    </Scaffold>
  );
}
