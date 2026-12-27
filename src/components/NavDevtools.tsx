'use client';

import { useEffect, useState } from 'react';
import { NavigationDevtools } from '@academix-admin/navigation-stack/devtools';

/**
 * Navigation devtools (Alt+N), drawn once the page is ready: the package draws nothing on the server but a <style> in the
 * browser, which made React throw away every public page the server had drawn. It renders nothing in production builds;
 * Playwright forces it on against those through window.__NAV_STACK_DEVTOOLS__.
 */
export default function NavDevtools() {
  const [ready, setReady] = useState(false);
  useEffect(() => setReady(true), []);
  return ready ? <NavigationDevtools /> : null;
}
