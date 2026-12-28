'use client';

import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { CommentIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import styles from './Help.module.css';

/** "Message us", floating over the help pages (owner, 28 Dec 2026): a person is one tap away wherever they stand. */
export default function MessageFab({ onWrite }: { onWrite: () => void }) {
  const { t } = useLanguage();
  return <><FloatingActionSpacer /><FloatingAction label={t('hc_fab')} icon={<CommentIcon size={22} />} onClick={onWrite} className={styles.fab} /></>;
}
