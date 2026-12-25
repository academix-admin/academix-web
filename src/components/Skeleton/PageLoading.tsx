'use client';

import { useState } from 'react';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useLanguage } from '@/context/LanguageContext';
import { useWaitedTooLong } from '@/hooks/use-component-state';
import { Bone, Skeleton, SkeletonList } from './Skeleton';
import styles from './Skeleton.module.css';

/**
 * A nested page or a sheet while its first data is on the way: its shape, then, after 12 seconds, a plain
 * "taking longer than usual" with Try again when the page can read again. `card` puts a summary block first.
 */
export default function PageLoading({ rows = 5, card = false, onRetry }: { rows?: number; card?: boolean; onRetry?: () => void }) {
  const { t } = useLanguage();
  const [tries, setTries] = useState(0);
  const slow = useWaitedTooLong(true, tries);
  if (slow) {
    return <ErrorView text={t('taking_long')} buttonText={onRetry ? t('try_again') : null} onButtonClick={onRetry ? () => { setTries((n) => n + 1); onRetry(); } : null} />;
  }
  return (
    <Skeleton label={t('loading')} className={styles.nested}>
      {card && <Bone h={132} r={16} />}
      <SkeletonList rows={rows} />
    </Skeleton>
  );
}
