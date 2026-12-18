'use client';

import { CheckCircleIcon, CloseIcon, ErrorIcon } from '@/components/Icons/Icons';
import styles from './Notice.module.css';

/**
 * The notice card (ACADEMIX_PLAN 5.4 shared pieces), the app's AcademixNoticeCard on the web. Shown by
 * `useErrorDialog`; announced to screen readers (role="alert").
 */
export default function Notice({
  message,
  tone = 'error',
  onClose,
  closeLabel,
}: {
  message: string;
  tone?: 'error' | 'success';
  onClose: () => void;
  closeLabel: string;
}) {
  return (
    <div className={styles.notice} role="alert">
      <span className={`${styles.icon} ${tone === 'error' ? styles.error : styles.success}`} aria-hidden="true">
        {tone === 'error' ? <ErrorIcon /> : <CheckCircleIcon />}
      </span>
      <p className={styles.message}>{message}</p>
      <button type="button" className={styles.close} onClick={onClose} aria-label={closeLabel}>
        <CloseIcon />
      </button>
    </div>
  );
}
