'use client';

import Rates from '@/app/(public)/rates/page';
import { useLanguage } from '@/context/LanguageContext';
import { resolvedParams } from '@/utils/resolved-params';
import GuideFrame from '../guide-frame/guide-frame';

export default function RatesPage() {
  const { t } = useLanguage();
  return <GuideFrame page={t('page_title_rates')} title={t('rates_text')}><Rates searchParams={resolvedParams({ req: 'payment' })} /></GuideFrame>;
}
