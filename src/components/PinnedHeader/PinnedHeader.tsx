'use client';

import { useEffect, useState, type ComponentProps } from 'react';
import { createPortal } from 'react-dom';
import { Header } from '@academix-admin/header';

/**
 * `Header` (position fixed), drawn into <body> so it stays pinned to the screen.
 *
 * Why: a page that is a size container (`container: page / inline-size`, so its CSS can follow its own
 * width) gets layout containment, and containment makes it the containing block of every
 * `position: fixed` child. A fixed header inside it stops being fixed to the screen and scrolls away
 * with the page. Portalled to <body>, it is outside the container again. Same props as `Header`.
 *
 * Before hydration it renders in place, where it sits at the top of the page anyway.
 */
export default function PinnedHeader(props: ComponentProps<typeof Header>) {
  const [body, setBody] = useState<HTMLElement | null>(null);
  useEffect(() => setBody(document.body), []);
  const header = <Header {...props} position="fixed" />;
  return body ? createPortal(header, body) : header;
}
