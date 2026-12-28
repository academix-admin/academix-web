'use client';

import { useLanguage } from '@/context/LanguageContext';

/** Under a box of words: nothing at first, then how many letters are left once most of the room is used. */
export default function Room({ used, of }: { used: number; of: number }) {
  const { t } = useLanguage();
  const left = Math.max(0, of - used);
  return <p role="status" style={{ minHeight: 20, margin: '-6px 0 0', fontSize: 14, color: left ? 'var(--muted)' : 'var(--danger)' }}>{used > of * 0.6 ? t('cap_room', { n: String(left) }) : ''}</p>;
}
