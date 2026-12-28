'use client';

import Instructions from '@/app/(public)/instructions/page';
import { useLanguage } from '@/context/LanguageContext';
import { resolvedParams } from '@/utils/resolved-params';
import GuideFrame from '../guide-frame/guide-frame';

export default function InstructionsPage() {
  const { t } = useLanguage();
  return <GuideFrame page={t('page_title_instructions')} title={t('instructions_text')}><Instructions searchParams={resolvedParams({ req: 'profile' })} /></GuideFrame>;
}
