'use client';

import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import Answer from '@/components/Help/Answer';
import PageLoading from '@/components/Skeleton/PageLoading';
import { ChevronRightIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useHelpPublic } from '@/lib/stacks/help-stack';
import styles from '@/components/Help/Help.module.css';

/** Where an answer leads: a tab, or a page over this one. */
const GOES: Record<string, { tab?: string; page?: string; label: string }> = {
  payment: { tab: 'payment-stack', label: 'payment_text' }, credit: { page: 'play_credit', label: 'pcr_title' }, security: { page: 'security_page', label: 'security' },
  devices: { page: 'device_sessions', label: 'devices_sessions' }, friends: { tab: 'rewards-stack', label: 'reward_text' }, quiz: { tab: 'quiz-stack', label: 'quiz_text' },
};

export default function HelpAnswerPage({ slug }: { slug?: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  const { data, failed, reload } = useHelpPublic(lang), a = data?.articles.find((x) => x.slug === slug), to = a && GOES[a.goes];
  nav.title(a?.title ?? t('help_text'));
  const go = () => { if (to?.page) void nav.push(to.page); else if (to?.tab) void nav.goToGroupId(to.tab, a?.goes === 'friends' ? { section: 'friends' } : undefined); };
  return (
    <Scaffold appBar={<Header title={t('help_text')} theme={theme} onBack={() => void nav.pop()} position="static" />}>
      {a ? <Answer a={a} near={data!.articles.filter((x) => x.topic === a.topic && x !== a).slice(0, 3)} onArticle={(x) => void nav.push('help_answer', { slug: x.slug })} onWrite={() => void nav.push('help_write', { from: a.slug })}
          go={to && <button type="button" className={styles.quiet} onClick={go}>{t('hc_go', { place: t(to.label) })}<ChevronRightIcon size={18} /></button>} />
        : failed || data ? <div className={styles.none}><p>{t(data ? 'hc_gone' : 'cf_load_failed')}</p>{!data && <button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button>}</div>
        : <div className={styles.page}><PageLoading card rows={2} onRetry={reload} /></div>}
    </Scaffold>
  );
}
