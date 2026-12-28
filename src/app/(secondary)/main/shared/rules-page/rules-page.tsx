'use client';

import Rules from '@/app/(public)/rules/page';
import { useLanguage } from '@/context/LanguageContext';
import { resolvedParams } from '@/utils/resolved-params';
import GuideFrame from '../guide-frame/guide-frame';

export default function RulesPage() {
  const { t } = useLanguage();
  return <GuideFrame page={t('page_title_rules')} title={t('rules_text')}><Rules searchParams={resolvedParams({ req: 'profile' })} /></GuideFrame>;
}
