'use client';

import Image from 'next/image';
import { useLanguage } from '@/context/LanguageContext';
import styles from './milestone-card.module.css';

/**
 * One mission or achievement (ACADEMIX_PLAN 5.4b), the same card on both pages and matching the app:
 * what to do and its reward, progress as a bar with "n of m", and one clear state: in progress (how
 * to do it), ready to claim (Claim), claimed (the play-credit code with Copy and when it expires) or
 * expired. Words, not colour alone, carry the state.
 */
export default function MilestoneCard({
  id, title, description, image, icon, rewardText, progressCount, progressRequired, rewarded, redeemCode,
  isExpired, expiryText, instruction, collecting, onCollect, onCopy,
}: {
  id: string; title: string; description: string; image?: string | null; icon: React.ReactNode;
  rewardText: string; progressCount: number; progressRequired: number; rewarded: boolean;
  redeemCode: string | null; isExpired: boolean; expiryText: string | null; instruction?: string | null;
  collecting: boolean; onCollect: () => void; onCopy: (code: string) => void;
}) {
  const { t } = useLanguage();
  const done = progressCount >= progressRequired;
  const pct = Math.min(100, Math.round((progressCount / Math.max(1, progressRequired)) * 100));
  const state = rewarded ? (isExpired ? 'expired' : 'claimed') : done ? 'ready' : 'progress';
  const chip = {
    progress: [t('ms_state_progress'), styles.chipQuiet],
    ready: [t('ms_state_ready'), styles.chipGood],
    claimed: [t('ms_state_claimed'), styles.chipGood],
    expired: [t('ms_state_expired'), styles.chipQuiet],
  }[state];

  return (
    <article className={styles.card} aria-labelledby={`ms-${id}`}>
      <div className={styles.head}>
        <span className={styles.icon} aria-hidden="true">
          {image ? <Image src={image} alt="" width={44} height={44} className={styles.img} /> : icon}
        </span>
        <div className={styles.words}>
          <h3 id={`ms-${id}`} className={styles.title}>{title}</h3>
          <p className={styles.desc}>{description}</p>
        </div>
        <span className={`${styles.chip} ${chip[1]}`}>{chip[0]}</span>
      </div>

      <div className={styles.meta}>
        <span className={styles.reward}>{t('ms_reward', { amount: rewardText })}</span>
        <span className={styles.count}>{t('ms_progress', { done: String(Math.min(progressCount, progressRequired)), total: String(progressRequired) })}</span>
      </div>
      <div className={styles.bar} role="progressbar" aria-valuemin={0} aria-valuemax={progressRequired} aria-valuenow={Math.min(progressCount, progressRequired)} aria-label={title}>
        <span style={{ width: `${pct}%` }} />
      </div>

      {state === 'progress' && instruction && <p className={styles.how}>{instruction}</p>}

      {state === 'ready' && (
        <button type="button" className={styles.claim} onClick={onCollect} disabled={collecting}>
          {collecting ? t('ms_claiming') : t('ms_claim', { amount: rewardText })}
        </button>
      )}

      {(state === 'claimed' || state === 'expired') && (
        redeemCode ? (
          <div className={styles.code}>
            <div className={styles.codeWords}>
              <span className={styles.codeLabel}>{t('ms_code_label')}</span>
              <span className={styles.codeValue}>{redeemCode}</span>
              <span className={styles.codeWhen}>{isExpired ? t('ms_code_expired') : expiryText ? t('ms_code_expires', { date: expiryText }) : t('ms_code_use')}</span>
            </div>
            {!isExpired && <button type="button" className={styles.copy} onClick={() => onCopy(redeemCode)}>{t('vtx_copy')}</button>}
          </div>
        ) : (
          <p className={styles.how}>{t('rewarded_text')}</p>
        )
      )}
    </article>
  );
}
