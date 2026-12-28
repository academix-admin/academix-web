import { useEffect } from 'react';

/** Presses the button that was tapped before this page could answer (lib/early-tap). Its box carries `data-early`. */
export function useEarlyTap() {
  useEffect(() => {
    const w = window as unknown as { __early?: { at: HTMLButtonElement | null; stop: () => void } }, early = w.__early;
    if (!early) return;
    early.stop(); delete w.__early;
    early.at?.removeAttribute('data-tapped');
    if (early.at?.isConnected) early.at.click();
  }, []);
}
