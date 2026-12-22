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
 *
 * A 16px band in the page colour is pinned at the top of the content, so after the header snaps away the
 * sections scroll under a little room instead of touching the top edge.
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
    >
      {/* Pinned to the top of the scrolling column: once the header has snapped away, the page keeps
          16px of room under the browser's edge (Chrome on Android showed content flush to the top,
          22 Dec). It sits between the header and the content, taking 16px of the gap the header
          leaves (its bottom padding is 16px less), so at rest nothing moves. */}
      <div className={styles.edge} aria-hidden="true" />
      <div className={`${frameClassName} ${styles.content}`}>{children}</div>
    </Scaffold>
  );
}
