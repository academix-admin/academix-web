'use client';

import type { ReactNode } from 'react';
import { ChevronRightIcon } from '@/components/Icons/Icons';
import styles from './ProfileMenu.module.css';

export type ProfileMenuItem<Id extends string | number = number> = {
  id: Id; label: string; icon: ReactNode; detail?: string;
  /** What it is set to now, at the end of the row. */
  value?: string;
  /** Leaves or removes something: red words, no arrow. */
  danger?: boolean;
};

/**
 * A titled list of places (Profile, Security): real buttons on the surface colour, each with its own icon. Without a `title` the
 * list stands alone, named by `label`. The app's PlaceList is the same.
 */
export default function ProfileMenu<Id extends string | number = number>({ title, label, items, onSelect, flush = false }: {
  title?: string;
  label?: string;
  items: ProfileMenuItem<Id>[];
  onSelect: (id: Id) => void;
  /** No side padding: the page around it already has its edges. */
  flush?: boolean;
}) {
  return (
    <section className={flush ? styles.sectionFlush : styles.section} aria-label={title ?? label}>
      {title && <h2 className={styles.title}>{title}</h2>}
      <ul className={styles.list}>
        {items.map((item) => (
          <li key={item.id}>
            <button type="button" className={`${styles.row} ${item.danger ? styles.danger : ''}`} onClick={() => onSelect(item.id)}>
              <span className={styles.icon} aria-hidden="true">{item.icon}</span>
              <span className={styles.text}>
                <span className={styles.label}>{item.label}</span>
                {item.detail && <span className={styles.detail}>{item.detail}</span>}
              </span>
              {item.value && <span className={styles.value}>{item.value}</span>}
              {!item.danger && <ChevronRightIcon size={20} aria-hidden="true" className={styles.chevron} />}
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}
