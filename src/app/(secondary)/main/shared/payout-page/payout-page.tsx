'use client';

import Payout from '@/app/(public)/payout/page';
import { useLanguage } from '@/context/LanguageContext';
import { resolvedParams } from '@/utils/resolved-params';
import GuideFrame from '../guide-frame/guide-frame';

export default function PayoutPage() {
  const { t } = useLanguage();
  return <GuideFrame page={t('page_title_payout')} title={t('payout_text')}><Payout searchParams={resolvedParams({ req: 'profile' })} /></GuideFrame>;
}
