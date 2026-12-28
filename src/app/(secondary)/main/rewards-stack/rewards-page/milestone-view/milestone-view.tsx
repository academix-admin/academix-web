'use client';

// Today's missions and the nearest medals on the Reward tab (owner, 28 Dec 2026): play first, the lists one tap away.
import { useEffect, useRef } from 'react';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { ChevronRightIcon } from '@/components/Icons/Icons';
import Medal from '@/components/Medal/Medal';
import { useLanguage } from '@/context/LanguageContext';
import type { ComponentStateProps } from '@/hooks/use-component-state';
import { fullness, isReady, nearest, nextStep, ofKind, waiting } from '@/lib/goals/goal-rules';
import { useGoals } from '@/lib/stacks/goals-stack';
import GoalRow from '../../goals/goal-row';
import goal from '../../goals/goals.module.css';
import styles from './milestone-view.module.css';

export default function MilestoneView({ onStateChange }: ComponentStateProps) {
  const { t, lang } = useLanguage(), nav = useNav(), { goals, failed, reload, collect } = useGoals(lang), n = (x: number) => x.toLocaleString(lang);
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  const report = useRef(onStateChange);
  report.current = onStateChange;
  const state = goals ? 'data' : failed ? 'error' : 'loading';
  useEffect(() => { report.current?.(state); }, [state]);
  if (!goals) return null;
  const more = (page: string, title: string, id: string, count: number) => (
    <button type="button" className={goal.more} onClick={() => void nav.push(page)}><h2 id={id}>{title}</h2>{count > 0 && <span>{t('ms_to_claim', { count: String(count) })}</span>}<ChevronRightIcon aria-hidden="true" /></button>
  );
  const medals = nearest(ofKind(goals, 'badge')), others = goals.goals.filter((g) => (g.kind === 'week' || g.kind === 'start') && isReady(g)).length;
  return (
    <>
      <section className={styles.section} aria-labelledby="missions-title">
        {more('mission_page', t('gl_today_missions'), 'missions-title', others)}
        <ul className={goal.list}>{ofKind(goals, 'day').map((g) => <GoalRow key={g.key} goal={g} onCollect={(k) => void collect(k)} />)}</ul>
      </section>
      <section className={styles.section} aria-labelledby="medals-title">
        {more('achievements_page', t('gl_medals'), 'medals-title', medals.filter(isReady).length)}
        <ul className={goal.strip}>
          {medals.slice(0, 8).map((g) => <li key={g.key}><button type="button" onClick={() => void nav.push('achievements_page')}><Medal picture={g.picture} tier={g.got} full={fullness(g)} size={72} shine={isReady(g)} /><b>{g.title ?? t('gl_secret')}</b><small>{isReady(g) ? t('gl_take', { n: n(waiting(g)) }) : g.secret ? '?' : t('ms_progress', { done: n(Math.min(g.have, nextStep(g))), total: n(nextStep(g)) })}</small></button></li>)}
        </ul>
      </section>
    </>
  );
}
