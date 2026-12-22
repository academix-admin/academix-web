'use client';

import type { ReactNode } from 'react';
import { Scaffold } from '@academix-admin/navigation-stack';
import styles from './TabScaffold.module.css';

/**
 * The frame of a tab's first page (Home, Rewards, Quiz, Payment, Profile): the title header travels
 * with the page and SNAPS, as store-manager's `PageScaffold headerScrolls` does on the same libraries.
 *
 * Before (20 Dec) the title was plain page content: scrolled away with the page and could stop half
 * on screen. navigation-stack's `Scaffold` with `appBarBehavior="scroll"` puts it first in the scroll
 * body, and `snap` settles it when scrolling stops: back in full when under half had gone, otherwise
 * gone. Never while a finger is down.
 *
 * `frameClassName` is the page's own column class (its width, edges and gaps): the header and the
 * content each get it, so the title still lines up with the sections beneath it at every width.
 */
export default function TabScaffold({
  title,
  frameClassName,
  children,
}: {
  title: ReactNode;
  frameClassName: string;
  children: ReactNode;
}) {
  return (
    <Scaffold
      appBar={<div className={`${frameClassName} ${styles.bar}`}>{title}</div>}
      appBarBehavior="scroll"
      snap
      // Owner, 22 Dec: room above the first section that belongs to the page, so when the header
      // snaps away your level doesn't touch the top (navigation-stack 1.15.0).
      contentInset={16}
    >
      <div className={`${frameClassName} ${styles.content}`}>{children}</div>
    </Scaffold>
  );
}
