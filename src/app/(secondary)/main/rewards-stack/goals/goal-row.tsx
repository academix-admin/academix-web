'use client';

import { useNav } from '@academix-admin/navigation-stack';
import { CheckIcon, StarIcon } from '@/components/Icons/Icons';
import { sign } from '@/components/Medal/Medal';
import { useLanguage } from '@/context/LanguageContext';
import { fullness, isDone, isReady, nextStep, waiting, type Goal } from '@/lib/goals/goal-rules';
import styles from './goals.module.css';

/** Where a goal is done. Nothing for "come back tomorrow". */
export function useGo(): (to: string) => (() => void) | null {
  const nav = useNav();
  return (to) => {
    switch (to) {
      case 'feed': case 'games': return () => void nav.goToGroupId('quiz-stack');
      case 'make': return () => void nav.push('feed_make');
      case 'friends': return () => void nav.goToGroupId('rewards-stack', { section: 'friends' });
      case 'profile': return () => void nav.push('edit_profile');
      case 'hunts': return () => void nav.push('hunts_page');
      default: return null;
    }
  };
}

/** One mission: its ring fills, a tap goes to where it is done, and when it is reached the whole row collects it. */
export default function GoalRow({ goal: g, onCollect }: { goal: Goal; onCollect: (key: string) => void }) {
  const { t, lang } = useLanguage(), to = useGo()(g.go), ready = isReady(g), done = isDone(g), n = (x: number) => x.toLocaleString(lang), need = nextStep(g);
  const tap = ready ? () => onCollect(g.key) : done ? null : to;
  const inside = (
    <>
      <span className={styles.ring} style={{ '--full': `${fullness(g) * 360}deg` } as React.CSSProperties} aria-hidden="true"><i>{done ? <CheckIcon /> : <svg viewBox="0 0 24 24"><path fill="currentColor" d={sign(g.picture)} /></svg>}</i></span>
      <span className={styles.words}><b>{g.title}</b><small>{g.line}</small></span>
      {ready ? <span className={styles.take}><StarIcon />{t('gl_take', { n: n(waiting(g)) })}</span>
        : <span className={styles.end}><b className={styles.worth}><StarIcon />{n(g.stars[0])}</b><small>{done ? t('gl_done') : t('ms_progress', { done: n(Math.min(g.have, need)), total: n(need) })}</small></span>}
    </>
  );
  const look = `${styles.row} ${ready ? styles.ready : ''} ${done ? styles.done : ''} ${g.picture === 'chest' ? styles.chest : ''}`;
  return <li>{tap ? <button type="button" className={look} onClick={tap}>{inside}</button> : <div className={look}>{inside}</div>}</li>;
}
