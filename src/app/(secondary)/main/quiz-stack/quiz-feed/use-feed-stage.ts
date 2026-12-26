import { useCallback, useEffect, useLayoutEffect, useRef, useSyncExternalStore } from 'react';
import { feedSound } from '@/lib/feed/feed-sound';

const onSound = (f: () => void) => feedSound.subscribe(f);
export const useSoundOn = () => useSyncExternalStore(onSound, feedSound.isOn, () => true);

/** Room for something beside the card. */
export function useWide() {
  return useSyncExternalStore(
    (f) => { const m = window.matchMedia('(min-width: 1180px)'); m.addEventListener('change', f); return () => m.removeEventListener('change', f); },
    () => window.matchMedia('(min-width: 1180px)').matches,
    () => false,
  );
}

/**
 * One screen at a time, for the Quiz tab's feed and the visitor's (/play, /q): which one is in view, moving to the next by hand,
 * arrow key or button, and the beat that goes with it. `list` changes when the screens do; `front` when the first one does.
 */
export function useFeedStage({ visible, at, list, front, beat, combo, goTo, onHide }: {
  visible: boolean; at: number; list: unknown; front: unknown; beat: string | undefined; combo: number; goTo: (at: number) => void; onHide?: () => void;
}) {
  const scroller = useRef<HTMLDivElement>(null);
  const atRef = useRef(at); atRef.current = at;
  const aim = useRef(at);   // where they are heading: two quick taps go two on, even while the first is still moving
  useEffect(() => { aim.current = at; }, [at]);
  const seen = useRef(visible); seen.current = visible;
  const settle = useCallback(() => {
    const el = scroller.current;
    if (el && el.clientHeight) el.scrollTo({ top: atRef.current * el.clientHeight, behavior: 'instant' as ScrollBehavior });
  }, []);
  useLayoutEffect(() => { if (visible) settle(); }, [visible, front, settle]);
  useEffect(() => {
    const el = scroller.current;
    if (!el) return;
    const size = new ResizeObserver(settle);
    size.observe(el);
    const view = new IntersectionObserver((entries) => {
      if (!seen.current) return;
      for (const e of entries) if (e.isIntersecting) goTo(Number((e.target as HTMLElement).dataset.at));
    }, { root: el, threshold: 0.6 });
    el.querySelectorAll('[data-at]').forEach((x) => view.observe(x));
    return () => { size.disconnect(); view.disconnect(); };
  }, [goTo, settle, list]);
  const step = useCallback((by: number) => {
    const el = scroller.current;
    if (!el || !el.clientHeight) return;
    aim.current = Math.min(Math.max(0, aim.current + by), Math.round(el.scrollHeight / el.clientHeight) - 1);
    el.scrollTo({ top: aim.current * el.clientHeight, behavior: 'smooth' });
  }, []);

  useEffect(() => {
    if (!visible || !beat) { feedSound.stop(); return; }
    feedSound.combo(combo);
    feedSound.play(beat);
  }, [visible, beat]);
  useEffect(() => {
    if (!visible) return;
    const start = () => feedSound.init();
    const hide = () => { feedSound.sleep(document.hidden); if (document.hidden) onHide?.(); };
    const keys = (e: KeyboardEvent) => {
      const el = e.target as HTMLElement | null;
      if (e.key !== 'ArrowDown' && e.key !== 'ArrowUp') return;
      if (document.querySelector('[role="dialog"]') || el?.closest('input,textarea,select')) return;
      e.preventDefault(); feedSound.init(); step(e.key === 'ArrowDown' ? 1 : -1);
    };
    window.addEventListener('pointerdown', start, { capture: true });
    window.addEventListener('keydown', keys);
    document.addEventListener('visibilitychange', hide);
    return () => {
      window.removeEventListener('pointerdown', start, { capture: true });
      window.removeEventListener('keydown', keys);
      document.removeEventListener('visibilitychange', hide);
    };
  }, [visible, step, onHide]);
  useEffect(() => () => feedSound.stop(), []);
  const lastAt = useRef(at);
  useEffect(() => { if (lastAt.current !== at) feedSound.swipe(); lastAt.current = at; }, [at]);

  return { scroller, step };
}

/** What a tap on an answer sounds and feels like. */
export function answered(right: boolean, combo: number) {
  feedSound.init(); feedSound.combo(combo);
  if (right) feedSound.right(combo); else feedSound.wrong();
  try { navigator.vibrate?.(right ? 18 : [30, 40, 30]); } catch { /* not allowed */ }
}
