'use client';

import { useEffect } from 'react';
import { reloadIfOutdated, reportError } from '@/lib/report-error';

/** The layout itself broke, so nothing of the app can be used here: no theme, no language, no components. */
export default function GlobalError({ error }: { error: Error & { digest?: string } }) {
  useEffect(() => { if (!reloadIfOutdated(error)) reportError(error, 'layout'); }, [error]);
  const fr = typeof navigator !== 'undefined' && navigator.language?.startsWith('fr');
  return (
    <html lang={fr ? 'fr' : 'en'}>
      <body style={{ margin: 0, minHeight: '100vh', display: 'grid', placeItems: 'center', fontFamily: 'system-ui, sans-serif', colorScheme: 'light dark' }}>
        <main style={{ maxWidth: 360, padding: 24, textAlign: 'center' }}>
          <h1 style={{ fontSize: 24 }}>{fr ? 'Un problème est survenu' : 'Something went wrong'}</h1>
          <p style={{ lineHeight: 1.5 }}>{fr ? 'Votre argent et vos parties sont en sécurité. Rechargez la page.' : 'Your money and games are safe. Reload the page.'}</p>
          <button type="button" onClick={() => window.location.reload()} style={{ minHeight: 48, padding: '0 28px', border: 0, borderRadius: 12, background: '#1c6b1e', color: '#fff', fontSize: 16, fontWeight: 700 }}>{fr ? 'Recharger' : 'Reload'}</button>
        </main>
      </body>
    </html>
  );
}
