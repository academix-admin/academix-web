import { useEffect, useState } from 'react';

/**
 * Whole seconds until `endAt`, ticking once a second for display (a clock, not a data fetch). 0 once
 * it has passed or when there is no end.
 */
export function useSecondsLeft(endAt: string | null | undefined): number {
  const left = () => (endAt ? Math.max(0, Math.floor((new Date(endAt).getTime() - Date.now()) / 1000)) : 0);
  const [seconds, setSeconds] = useState(left);
  useEffect(() => {
    setSeconds(left());
    if (!endAt) return;
    const id = setInterval(() => {
      const s = left();
      setSeconds(s);
      if (s <= 0) clearInterval(id);
    }, 1000);
    return () => clearInterval(id);
  }, [endAt]);
  return seconds;
}
