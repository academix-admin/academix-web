'use client';

import { useEffect, useRef } from 'react';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useHunts } from '@/lib/stacks/hunts-stack';
import { useOpen } from '@/lib/stacks/open-stack';
import type { ComponentStateProps } from '@/hooks/use-component-state';
import styles from '../milestone-view/milestone-view.module.css';

/**
 * Earn more (ACADEMIX_PLAN 5.4m/5.4n, _earn_01; owner 24 Dec 2026): play credit from rewarded adverts (advertisers'
 * money) and sponsored hunts; while paid games are shut credit has nothing to pay for, so only checking answers stays. Two rows in the Rewards list style; each opens its page.
 */
export default function EarnMore({ onStateChange }: ComponentStateProps) {
  const nav = useNav();
  const { games } = useOpen();
  const { t } = useLanguage();
  const { hunts: list, reload } = useHunts();
  const hunts = list?.length ?? 0;
  usePageLifecycle(nav, { onResume: reload }, [reload]);   // a hunt that opened while this page was out of sight
  const report = useRef(onStateChange);
  report.current = onStateChange;

  useEffect(() => { report.current?.('data'); }, []);   // the rows are useful before the count arrives

  return (
    <section className={styles.section} aria-labelledby="earn-more">
      <h2 id="earn-more" className={styles.title}>{t('earn_more_title')}</h2>
      <ul className={styles.list}>
        {games && <li>
          <button type="button" className={styles.row} onClick={() => nav.push('watch_earn')}>
            <span className={styles.icon} aria-hidden="true">
              <svg viewBox="0 0 24 24" fill="currentColor"><path d="M8 5.14v13.72a1 1 0 0 0 1.52.85l10.6-6.86a1 1 0 0 0 0-1.7L9.52 4.29A1 1 0 0 0 8 5.14Z" /></svg>
            </span>
            <span className={styles.text}>
              <span className={styles.label}>{t('earn_watch')}</span>
              <span className={styles.detail}>{t('earn_watch_detail')}</span>
            </span>
            <span className={styles.chevron} aria-hidden="true">›</span>
          </button>
        </li>}
        {games && <li>
          <button type="button" className={styles.row} onClick={() => nav.push('hunts_page')}>
            <span className={styles.icon} aria-hidden="true">
              <svg viewBox="0 0 24 24" fill="currentColor"><path d="M10.5 3a7.5 7.5 0 0 1 5.96 12.05l4.25 4.24-1.42 1.42-4.24-4.25A7.5 7.5 0 1 1 10.5 3Zm0 2a5.5 5.5 0 1 0 0 11 5.5 5.5 0 0 0 0-11Z" /></svg>
            </span>
            <span className={styles.text}>
              <span className={styles.label}>{t('earn_hunts')}</span>
              <span className={styles.detail}>{hunts ? t('earn_hunts_live', { n: String(hunts) }) : t('earn_hunts_detail')}</span>
            </span>
            {hunts ? <span className={styles.claim}>{t('earn_live')}</span> : <span className={styles.chevron} aria-hidden="true">›</span>}
          </button>
        </li>}
        <li>
          <button type="button" className={styles.row} onClick={() => nav.push('check_answers')}>
            <span className={styles.icon} aria-hidden="true">
              <svg viewBox="0 0 24 24" fill="currentColor"><path d="M9 16.2 4.8 12l-1.4 1.4L9 19 21 7l-1.4-1.4L9 16.2Z" /></svg>
            </span>
            <span className={styles.text}>
              <span className={styles.label}>{t('earn_check')}</span>
              <span className={styles.detail}>{t('earn_check_detail')}</span>
            </span>
            <span className={styles.chevron} aria-hidden="true">›</span>
          </button>
        </li>
        {games && <li>
          <button type="button" className={styles.row} onClick={() => nav.push('my_adverts')}>
            <span className={styles.icon} aria-hidden="true">
              <svg viewBox="0 0 24 24" fill="currentColor"><path d="M3 10v4a1 1 0 0 0 1 1h2l4.3 3.6A1 1 0 0 0 12 17.8V6.2a1 1 0 0 0-1.7-.8L6 9H4a1 1 0 0 0-1 1Zm13.5 2a4.5 4.5 0 0 0-2.5-4v8a4.5 4.5 0 0 0 2.5-4ZM14 3.2v2.1a7 7 0 0 1 0 13.4v2.1a9 9 0 0 0 0-17.6Z" /></svg>
            </span>
            <span className={styles.text}>
              <span className={styles.label}>{t('earn_advertise')}</span>
              <span className={styles.detail}>{t('earn_advertise_detail')}</span>
            </span>
            <span className={styles.chevron} aria-hidden="true">›</span>
          </button>
        </li>}
        {games && <li>
          <button type="button" className={styles.row} onClick={() => nav.push('gift_codes')}>
            <span className={styles.icon} aria-hidden="true">
              <svg viewBox="0 0 24 24" fill="currentColor"><path d="M20 7h-2.2A3 3 0 0 0 12 4.4 3 3 0 0 0 6.2 7H4a1 1 0 0 0-1 1v3a1 1 0 0 0 1 1h.5v7a1 1 0 0 0 1 1h13a1 1 0 0 0 1-1v-7h.5a1 1 0 0 0 1-1V8a1 1 0 0 0-1-1Zm-5-1a1 1 0 1 1 0 2h-2a2 2 0 0 1 2-2ZM9 6a2 2 0 0 1 2 2H9a1 1 0 1 1 0-2Zm2 13H6.5v-7H11Zm0-9H5V9h6Zm6.5 9H13v-7h4.5Zm1.5-9h-6V9h6Z" /></svg>
            </span>
            <span className={styles.text}>
              <span className={styles.label}>{t('gift_entry')}</span>
              <span className={styles.detail}>{t('gift_entry_detail')}</span>
            </span>
            <span className={styles.chevron} aria-hidden="true">›</span>
          </button>
        </li>}
      </ul>
    </section>
  );
}
