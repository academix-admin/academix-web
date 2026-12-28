'use client';

import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import HelpHome from '@/components/Help/HelpHome';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useHelpMe, useHelpPublic } from '@/lib/stacks/help-stack';
import { useUserData } from '@/lib/stacks/user-stack';

/** Help inside the app: my name, my messages, the answers (components/Help/HelpHome). */
export default function HelpHomePage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('help_text'));
  const { data, failed, reload } = useHelpPublic(lang), { me, reload: again } = useHelpMe(userData?.usersId);
  usePageLifecycle(nav, { onResume: () => { reload(); again(); } }, [reload, again]);
  return (
    <Scaffold appBar={<Header title={t('help_text')} theme={theme} onBack={() => void nav.pop()} position="static" />}>
      <HelpHome data={data} failed={failed} name={userData?.usersNames?.trim().split(' ')[0]} me={me} onRetry={reload} onArticle={(a) => void nav.push('help_answer', { slug: a.slug })}
        onWrite={(q) => void nav.push('help_write', q ? { q } : {})} onMessages={() => void nav.push('help_messages')} onTalk={(r) => void nav.push('help_talk', { id: r.id })} />
    </Scaffold>
  );
}
