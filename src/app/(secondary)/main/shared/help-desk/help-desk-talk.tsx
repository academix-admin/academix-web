'use client';

import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useUserData } from '@/lib/stacks/user-stack';
import DeskTalk from './desk-talk';
import styles from '@/components/Help/Help.module.css';

/** One talk from the desk, on a phone. */
export default function HelpDeskTalkPage({ id = '' }: { id?: string }) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('hd_title'));
  return <Scaffold bodyClassName={styles.fill} bodyStyle={{ overflowY: 'hidden' }} appBar={<Header title={t('hd_title')} theme={theme} onBack={() => void nav.pop()} position="static" />}><DeskTalk id={id} usersId={userData?.usersId ?? ''} /></Scaffold>;
}
