'use client';

import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import HelpWrite from '@/components/Help/HelpWrite';
import PageLoading from '@/components/Skeleton/PageLoading';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { openedTalk, useHelpPublic } from '@/lib/stacks/help-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import styles from '@/components/Help/Help.module.css';

/** A new message. `about`: a payment of theirs. `from`: the answer that was not enough. `q`: what they searched for. Sent, this page becomes the talk. */
export default function HelpWritePage({ about, from, q }: { about?: string; from?: string; q?: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('hc_write'));
  const { data } = useHelpPublic(lang), me = userData?.usersId;
  return (
    <Scaffold appBar={<Header title={t('hc_write')} theme={theme} onBack={() => void nav.pop()} position="static" />}>
      {!me ? <div className={styles.page}><PageLoading card rows={2} /></div>
        : <HelpWrite usersId={me} place={about ? '/main payment' : from ? `/main help ${from}` : '/main help'} about={about} text={q} articles={data?.articles ?? []} onArticle={(a) => void nav.push('help_answer', { slug: a.slug })}
            onSent={(m) => { openedTalk(m.id, m.no, m.kind, m.body, m.picture, me); void nav.replace('help_talk', { id: m.id }); }} />}
    </Scaffold>
  );
}
