'use client';

import { useState } from 'react';
import { useStepBack } from '@/hooks/useStepBack';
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
  const [all, setAll] = useState(false), back = useStepBack(all ? 'all' : null, () => (all ? setAll(false) : void nav.pop()));
  usePageLifecycle(nav, { onResume: () => { reload(); again(); } }, [reload, again]);
  return (
    <Scaffold appBar={<Header title={t('help_text')} theme={theme} onBack={back} position="static" />}>
      <HelpHome data={data} failed={failed} name={userData?.usersNames?.trim().split(' ')[0]} me={me} all={all} onAll={() => setAll(true)} onRetry={reload} onArticle={(a) => void nav.push('help_answer', { slug: a.slug })}
        onWrite={(q) => void nav.push('help_write', q ? { q } : {})} onMessages={() => void nav.push('help_messages')} onTalk={(r) => void nav.push('help_talk', { id: r.id })} />
    </Scaffold>
  );
}
