'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { claimOverlay, isOverlayClaimed, readOverlayFragment, releaseOverlay, useIsActiveStack, useIsTop, useNav, writeOverlayFragment } from '@academix-admin/navigation-stack';

/**
 * Back inside a page that asks one thing a screen. The page's own Back went a step back while the browser's Back (and a phone's back
 * gesture) left the whole page, with everything answered. Now each step on the way is a place in the browser's history, so both do the same.
 *
 *   const back = useStepBack(at > 0 ? at : null, () => (at > 0 ? put({ at: at - 1 }) : void nav.pop()));
 *   <Header onBack={back} … />
 *
 * `step` names the screen now on show, or null when Back should leave the page (the first screen, or "it is sent"). `goBack` stays the only
 * place that decides where Back goes; history only has to hold at least one place to go back from while there is a step behind.
 * The history places belong to overlay-route, so navigation-stack counts them and leaving the page steps over all of them.
 */
export function useStepBack(step: string | number | null, goBack: () => void): () => void {
  const nav = useNav(), top = useIsTop(), tab = useIsActiveStack(), shown = top && tab;
  const [uid] = useState(() => nav.peek()?.uid), mine = `step:${uid ?? nav.id}:`;
  /** How many places this page holds above its own, as far as it knows. */
  const held = useRef(0), last = useRef(step), now = useRef(step), back = useRef(goBack), page = useRef(''), live = useRef(shown), stepping = useRef(false);
  const [look, again] = useState(0);
  back.current = goBack; live.current = shown; now.current = step;

  /** How many of our places the browser is standing on; null on a sheet's place, or anyone else's. */
  const standing = useCallback(() => {
    const name = readOverlayFragment();
    return name === null ? 0 : name.startsWith(mine) ? Number(name.slice(mine.length)) || 0 : null;
  }, [mine]);

  useEffect(() => {
    if (!shown) return;
    // A tick later: a page that opens half answered must first have its own address, or its step would be written on the page before.
    const timer = window.setTimeout(() => {
      page.current = here(nav.id);
      const on = standing();
      if (on === null) return;                               // a sheet is closing: its step back brings us here again
      const was = last.current;
      last.current = step;
      held.current = on;                                     // after a reload, or back on this tab, the browser knows best
      const forward = was !== step && !stepping.current;     // a step back already used its own place
      stepping.current = false;
      if (step === null) {
        // Nothing behind any more (it is sent, or the first screen): one Back must leave, so the places go too.
        if (on > 0 && nav.peek()?.uid === uid) { held.current = 0; window.history.go(-on); }
        return;
      }
      if (!forward && on > 0) return;
      held.current = on + 1;
      writeOverlayFragment(mine + held.current, 'push');
      claimOverlay(mine + held.current);
    }, 0);
    return () => window.clearTimeout(timer);
  }, [shown, step, look, mine, standing, nav, uid]);

  useEffect(() => {
    const popped = () => {
      if (!live.current || here(nav.id) !== page.current) return;  // another page, or another tab: not a step of this one
      const on = standing();
      if (on === null) {
        // A sheet that is gone, left under the step it opened: nothing to see there, so go one further.
        if (!isOverlayClaimed(readOverlayFragment() ?? '')) window.history.back();
        return;
      }
      if (on > held.current) { window.history.go(held.current - on); return; }   // Forward has nothing to show
      if (on === held.current) { again((n) => n + 1); return; }
      for (let n = held.current; n > on; n--) releaseOverlay(mine + n);
      held.current = on;
      stepping.current = true;
      back.current();
      again((n) => n + 1);                                   // refused (busy)? the place is put back
    };
    window.addEventListener('popstate', popped);
    return () => { window.removeEventListener('popstate', popped); for (let n = 1; n <= held.current; n++) releaseOverlay(mine + n); };
  }, [mine, standing, nav]);

  return useCallback(() => {
    if (held.current > 0 && now.current !== null && standing() === held.current) window.history.back();
    else back.current();
  }, [standing]);
}

/** This tab's own part of the address. The other tabs write theirs into the same place whenever they like. */
function here(stack: string): string {
  const tab = stack.slice(stack.lastIndexOf(':') + 1), all = new URLSearchParams(window.location.search).get('nav') ?? '';
  return `${window.location.pathname} ${all.split('|').find((x) => x.startsWith(`${tab}:`)) ?? all}`;
}
