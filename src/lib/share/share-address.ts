import { useEffect } from 'react';
import { getSiteUrl } from '@/lib/site-url';
import { withRef } from './share-link';

/**
 * What is on screen has an address of its own, like a video on TikTok (owner, 29 Dec 2026: "/play/{id}"). A phone browser's own Share sends
 * the page's canonical link, so that link follows what is being looked at; the last page to say so wins, and leaving gives it back. A signed-in
 * person's link also says who sent it. `bar`: the address bar follows too (the visitor's feed; the signed-in pages' bar belongs to navigation-stack).
 */
type Said = { url: string };
const said: Said[] = [];
let first: string | null | undefined;

function show() {
  let link = document.querySelector<HTMLLinkElement>('link[rel="canonical"]');
  if (first === undefined) first = link?.href ?? null;
  const url = said[said.length - 1]?.url ?? first;
  if (!url) { link?.remove(); first = undefined; return; }
  if (!link) { link = document.createElement('link'); link.rel = 'canonical'; document.head.appendChild(link); }
  if (link.href !== url) link.href = url;
  if (!said.length) first = undefined;
}

/** A moment after they stop, so a quick swipe through ten cards does not write ten addresses. */
const SETTLE_MS = 350;
export function useShareAddress(path: string | null | undefined, { username, bar = false }: { username?: string | null; bar?: boolean } = {}) {
  useEffect(() => {
    if (!path) return;
    const mine: Said = { url: withRef(`${getSiteUrl()}${path}`, username) };
    said.push(mine);
    const later = window.setTimeout(() => {
      show();
      if (!bar || window.location.pathname + (path.includes('?') ? window.location.search : '') === path) return;
      // Safari refuses when it has been asked too often; the page is unaffected.
      try { window.history.replaceState(null, '', path); } catch { /* the next card asks again */ }
    }, SETTLE_MS);
    return () => { window.clearTimeout(later); said.splice(said.indexOf(mine), 1); show(); };
  }, [path, username, bar]);
}
