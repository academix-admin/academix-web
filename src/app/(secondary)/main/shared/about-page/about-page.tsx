'use client';

import About from '@/app/(public)/about/page';
import { useLanguage } from '@/context/LanguageContext';
import { resolvedParams } from '@/utils/resolved-params';
import GuideFrame from '../guide-frame/guide-frame';

export default function AboutPage() {
  const { t } = useLanguage();
  return <GuideFrame page={t('page_title_about')} title={t('about_text')}><About searchParams={resolvedParams({ req: 'profile' })} /></GuideFrame>;
}
