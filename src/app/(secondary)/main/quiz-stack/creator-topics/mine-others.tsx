'use client';

import { useLanguage } from '@/context/LanguageContext';
import styles from '../creator-flow.module.css';

export type Whose = 'yours' | 'others';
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
