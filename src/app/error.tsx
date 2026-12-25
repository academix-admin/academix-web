'use client';

import { useEffect } from 'react';
import ProblemPage from '@/components/ProblemPage/ProblemPage';
import { reloadIfOutdated, reportError } from '@/lib/report-error';

export default function ErrorPage({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  useEffect(() => { if (!reloadIfOutdated(error)) reportError(error, 'page'); }, [error]);
  return <ProblemPage kind="broken" onRetry={reset} />;
}
