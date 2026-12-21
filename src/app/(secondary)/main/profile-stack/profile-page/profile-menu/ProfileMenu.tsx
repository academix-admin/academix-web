'use client';

import type { ReactNode } from 'react';
import { ChevronRightIcon } from '@/components/Icons/Icons';
import styles from './ProfileMenu.module.css';

export type ProfileMenuItem = { id: number; label: string; icon: ReactNode; detail?: string };

/**
 * A titled list of places on the Profile tab (Accounts, Links, Contacts, Legal), drawn once for all
 * four (ACADEMIX_PLAN 5.4b, 21 Dec). Rows are real buttons (they were clickable divs a keyboard could
 * not reach), on the surface colour with the icon in accent green on a soft circle. Accounts used to
 * be one solid green block, so nothing in it stood out. The app's AcademixProfilePack is the same.
 */
export default function ProfileMenu({
  title, items, onSelect, flush = false,
}: {
  title: string;
  items: ProfileMenuItem[];
  onSelect: (id: number) => void;
  /** No side padding: the page around it already has its edges (the Security page). */
  flush?: boolean;
}) {
  return (
    <section className={flush ? styles.sectionFlush : styles.section} aria-label={title}>
      <h2 className={styles.title}>{title}</h2>
      <ul className={styles.list}>
        {items.map((item) => (
          <li key={item.id}>
            <button type="button" className={styles.row} onClick={() => onSelect(item.id)}>
              <span className={styles.icon} aria-hidden="true">{item.icon}</span>
              <span className={styles.text}>
                <span className={styles.label}>{item.label}</span>
                {item.detail && <span className={styles.detail}>{item.detail}</span>}
              </span>
              <ChevronRightIcon size={18} aria-hidden="true" className={styles.chevron} />
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}
