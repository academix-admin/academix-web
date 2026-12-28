'use client';

import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { Avatar } from '@academix-admin/avatar';
import TalkView from '@/components/Help/TalkView';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useTalk } from '@/lib/stacks/help-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import styles from '@/components/Help/Help.module.css';

/** One message of mine as a live talk, with who is answering at the top. */
export default function HelpTalkPage({ id = '' }: { id?: string }) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav(), h = useTalk(id, false), who = h.talk?.agent;
  usePageLifecycle(nav, { onResume: h.reload }, [h.reload]);
  nav.title(who?.name ?? t('hc_messages'));
  const title = who ? <span className={styles.who}><Avatar src={who.image} name={who.name} size={36} alt="" className={who.on ? styles.on : undefined} /><span>{who.name}<small>{t(who.on ? 'hc_here' : 'hc_from_academix')}</small></span></span> : 'Academix';
  return (
    <Scaffold bodyClassName={styles.fill} bodyStyle={{ overflowY: 'hidden' }} appBar={<Header title={title} theme={theme} onBack={() => void nav.pop()} position="static" />}>
      <TalkView talk={h} usersId={userData?.usersId ?? ''} />
    </Scaffold>
  );
}
