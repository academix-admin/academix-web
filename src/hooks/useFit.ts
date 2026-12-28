import { useEffect, useLayoutEffect, useRef } from 'react';

const useBefore = typeof window === 'undefined' ? useEffect : useLayoutEffect;
const LEVELS = 3;

/**
 * Whatever someone writes, and however short the phone, a question and its answers fit the room they have (owner, 28 Dec 2026).
 * The box says how much it needs through `data-fit`: 0 as designed, then 1, 2, 3, each a step smaller in the page's own CSS. The first that
 * fits is used, before anything is drawn; when even the smallest does not, the box scrolls and `data-more` fades its foot to say so.
 *
 * It is measured on a copy, so what is on the screen keeps its movement. `key`: what changes the words (the question, whether it is answered).
 * Again when the room changes, a picture arrives or the font does.
 */
export function useFit<T extends HTMLElement>(key: string) {
  const ref = useRef<T>(null);
  useBefore(() => {
    const el = ref.current;
    if (!el?.parentElement) return;
    let frame = 0;
    const run = () => {
      if (!el.isConnected || !el.clientWidth) return;
      const most = parseFloat(getComputedStyle(el).maxHeight), room = Number.isNaN(most) ? el.parentElement!.clientHeight : most;
      const copy = el.cloneNode(true) as HTMLElement;
      copy.setAttribute('aria-hidden', 'true'); copy.inert = true;
      copy.querySelectorAll('[id],[name]').forEach((x) => { x.removeAttribute('id'); x.removeAttribute('name'); });
      copy.style.cssText = `position:absolute;visibility:hidden;pointer-events:none;top:0;left:0;margin:0;height:auto;min-height:0;max-height:none;overflow:visible;width:${el.offsetWidth}px`;
      el.parentElement!.append(copy);
      let level = 0;
      for (; ; level++) { copy.dataset.fit = String(level); if (level === LEVELS || copy.offsetHeight <= room + 1) break; }
      const more = copy.offsetHeight > room + 1;
      copy.remove();
      el.dataset.fit = String(level);
      if (more) el.dataset.more = ''; else delete el.dataset.more;
    };
    const soon = () => { cancelAnimationFrame(frame); frame = requestAnimationFrame(run); };
    run();
    const seen = new ResizeObserver(soon);
    seen.observe(el.parentElement);
    if (getComputedStyle(el).maxHeight === 'none') seen.observe(el);   // what is under the question comes and goes (the answers, the reason)
    el.addEventListener('load', soon, true);
    void document.fonts?.ready.then(soon);
    return () => { cancelAnimationFrame(frame); seen.disconnect(); el.removeEventListener('load', soon, true); };
  }, [key]);
  return ref;
}
