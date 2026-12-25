'use client';

import { useLanguage } from '@/context/LanguageContext';

export type SealKind = 'person' | 'business' | null | undefined;

/** The round seal by a name: blue for a person, gold for a business, checked by Academix (Part XI). Draws nothing without one. */
export default function Seal({ kind, size = 18 }: { kind: SealKind; size?: number }) {
  const { t } = useLanguage();
  if (kind !== 'person' && kind !== 'business') return null;
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" role="img" aria-label={t(kind === 'person' ? 'vf_person' : 'vf_business')} style={{ flex: 'none', display: 'inline-block', verticalAlign: '-0.18em' }}>
      <circle cx="12" cy="12" r="8" fill="#fff" />
      <path fill={kind === 'person' ? '#1d6fe0' : '#b97a00'} d="M23 12l-2.44-2.78.34-3.68-3.61-.82-1.89-3.18L12 3 8.6 1.54 6.71 4.72l-3.61.81.34 3.68L1 12l2.44 2.78-.34 3.69 3.61.82 1.89 3.18L12 21l3.4 1.46 1.89-3.18 3.61-.82-.34-3.68L23 12zm-13 5l-4-4 1.41-1.41L10 14.17l6.59-6.59L18 9l-8 8z" />
    </svg>
  );
}
