import { useEffect } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { ClockIcon } from '@/components/Icons/Icons';
import { feedSound } from '@/lib/feed/feed-sound';
import styles from './Moment.module.css';

/** How long the "Question 2 of 5" card stays at least. No question's clock runs while it is up. */
export const CARD_MS = 800;
export const wait = (ms: number) => new Promise<void>((done) => { window.setTimeout(done, ms); });

/**
 * The breath between two questions (owner, 28 Dec 2026: "so people know that the question has changed"). It also covers the wait for
 * the next question, so an answered one never hangs on the screen. Past the last question it only waits for the score.
 */
export function Between({ n, total, error, onRetry, say }: { n: number; total: number; error?: string | null; onRetry?: () => void; say?: string | null }) {
  const { t } = useLanguage();
  useEffect(() => { if (n <= total) feedSound.swipe(); }, [n, total]);
  if (error) return <div className={styles.moment} role="alert"><p>{error}</p><button type="button" className={styles.again} onClick={onRetry}>{t('try_again')}</button></div>;
  if (n > total) return <div className={styles.moment} role="status" aria-label={t('loading')}><div className={styles.dots}><i /><i /><i /></div></div>;
  return (
    <div className={styles.moment} role="status">
      <div className={styles.tile} key={n}>
        <span>{t(n === total && total > 1 ? 'qp_last_question' : 'qp_question')}</span>
        <strong>{n}</strong>
        <span>{t('qp_of', { total: String(total) })}</span>
      </div>
      {say && <p>{say}</p>}
    </div>
  );
}

/** Time ran out: said large, over the picture. `brief`: it leaves again, for a page that goes on to say why. */
export function TimeUp({ brief = false }: { brief?: boolean }) {
  const { t } = useLanguage();
  return <div className={`${styles.up} ${brief ? styles.brief : ''}`} role="status"><span aria-hidden="true"><ClockIcon size={56} /></span><strong>{t('qp_times_up')}</strong></div>;
}
