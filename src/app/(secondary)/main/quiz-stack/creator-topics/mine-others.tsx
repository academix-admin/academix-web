'use client';

import { useLanguage } from '@/context/LanguageContext';
import styles from '../creator-flow.module.css';

export type Whose = 'yours' | 'others';
export type Lists<T> = { yours: T[]; others: T[]; moreYours: boolean; moreOthers: boolean };
/** The first page read again, behind what is shown: whatever was already scrolled to stays under it. */
export function readAgain<T>(now: Lists<T>, was: Lists<T> | null, id: (one: T) => string): Lists<T> {
  const join = (first: T[], more: boolean, held: T[] = [], heldMore = false): [T[], boolean] => {
    const has = new Set(first.map(id)), rest = more ? held.filter((x) => !has.has(id(x))) : [];
    return rest.length ? [[...first, ...rest], heldMore] : [first, more];
  };
  const [yours, moreYours] = join(now.yours, now.moreYours, was?.yours, was?.moreYours), [others, moreOthers] = join(now.others, now.moreOthers, was?.others, was?.moreOthers);
  return { yours, others, moreYours, moreOthers };
}
/** One list at a time: yours, or other creators' (never two growing lists on one page). */
export default function MineOthers({ value, onPick }: { value: Whose; onPick: (v: Whose) => void }) {
  const { t } = useLanguage();
  return (
    <div className={styles.whose} role="tablist" aria-label={t('cf_whose')}>
      {(['yours', 'others'] as const).map((v) => (
        <button key={v} type="button" role="tab" aria-selected={value === v} onClick={() => onPick(v)}>{t(v === 'yours' ? 'cf_yours' : 'cf_others')}</button>
      ))}
    </div>
  );
}
