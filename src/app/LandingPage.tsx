'use client';

import CachedSuspense from '@/components/CachedSuspense';
import styles from './page.module.css';
import type { Open } from '@/lib/open/open-rules';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import LandingHeader from '@/components/LandingHeader/LandingHeader';
import LandingFooter from '@/components/LandingFooter/LandingFooter';
import PracticeFab from '@/components/PracticeFab/PracticeFab';
import RefCapture from '@/components/RefCapture/RefCapture';
import LandingHero from '@/components/LandingHero/LandingHero';
import IntroPanels from '@/components/IntroPanels/IntroPanels';
import LandingRoles from '@/components/LandingRoles/LandingRoles';
import LandingFeatures from '@/components/LandingFeatures/LandingFeatures';
import Instructions from './(public)/instructions/page';
import Payout from './(public)/payout/page';
import Rates from './(public)/rates/page';
import { resolvedParams } from '@/utils/resolved-params';

/** `open`: read on the server, so a shut prize is never shown first. */
export default function LandingPage({ open }: { open: Open }) {
  const { theme, applyTheme } = useTheme();
  const { t } = useLanguage();

  return (
    <div className={`${applyTheme(styles, 'landingContainer')}`}>
      <LandingHeader />
      {/* The app's three intro slides, in the same order (ACADEMIX_PLAN 5.4, pair E1). */}
      <LandingHero games={open.games} />
      <IntroPanels />
      <LandingRoles />
      <CachedSuspense cached={true}>
        <Instructions searchParams={resolvedParams({ req: 'landing' })} />
      </CachedSuspense>
      <LandingFeatures games={open.games} />
      {open.games && <CachedSuspense cached={true}>
        <Payout searchParams={resolvedParams({ req: 'landing' })} />
        <Rates searchParams={resolvedParams({ req: 'landing'})} />
      </CachedSuspense>}
      <LandingFooter />
      <PracticeFab />
      <RefCapture />
    </div>
  );
}


