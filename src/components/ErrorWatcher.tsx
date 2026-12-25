'use client';

import { useEffect } from 'react';
import { reloadIfOutdated, reportError } from '@/lib/report-error';

/** Failures no page catches: a throw in a tap or a timer, a promise nobody waited for. Draws nothing. */
export default function ErrorWatcher() {
  useEffect(() => {
    const onError = (e: ErrorEvent) => { if (!reloadIfOutdated(e.error)) reportError(e.error ?? e.message, 'script'); };
    const onReject = (e: PromiseRejectionEvent) => { if (!reloadIfOutdated(e.reason)) reportError(e.reason, 'promise'); };
    window.addEventListener('error', onError);
    window.addEventListener('unhandledrejection', onReject);
    return () => { window.removeEventListener('error', onError); window.removeEventListener('unhandledrejection', onReject); };
  }, []);
  return null;
}
