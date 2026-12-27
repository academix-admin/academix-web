'use client';

import CachedSuspense from '@/components/CachedSuspense';
import styles from './page.module.css';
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

export default function LandingPage() {
  const { theme, applyTheme } = useTheme();
  const { t } = useLanguage();

  return (
    <div className={`${applyTheme(styles, 'landingContainer')}`}>
      <LandingHeader />
      {/* The app's three intro slides, in the same order (ACADEMIX_PLAN 5.4, pair E1). */}
      <LandingHero />
      <IntroPanels />
      <LandingRoles />
      <CachedSuspense cached={true}>
        <Instructions searchParams={resolvedParams({ req: 'landing' })} />
      </CachedSuspense>
      <LandingFeatures />
      <CachedSuspense cached={true}>
        <Payout searchParams={resolvedParams({ req: 'landing' })} />
        <Rates searchParams={resolvedParams({ req: 'landing'})} />
      </CachedSuspense>
      <LandingFooter />
      <PracticeFab />
      <RefCapture />
    </div>
  );
}


