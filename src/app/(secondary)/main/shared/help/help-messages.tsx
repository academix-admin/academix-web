'use client';

import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import TalkRows from '@/components/Help/TalkRows';
import PageLoading from '@/components/Skeleton/PageLoading';
import { EditNoteIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useTalks } from '@/lib/stacks/help-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import styles from '@/components/Help/Help.module.css';

/** Everything I wrote to Academix, newest first. */
export default function HelpMessagesPage() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('hc_messages'));
  const { page, failed, more, reload, loadMore } = useTalks(userData?.usersId ?? '');
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  const write = () => void nav.push('help_write');
  return (
    <Scaffold appBar={<Header title={t('hc_messages')} theme={theme} onBack={() => void nav.pop()} position="static" rightContent={<button type="button" className={styles.icon} aria-label={t('hc_write')} onClick={write}><EditNoteIcon size={26} /></button>} />}>
      <div className={styles.page}>
        {!page ? (failed ? <div className={styles.none}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div> : <PageLoading card rows={4} onRetry={reload} />)
          : !page.items.length ? <div className={styles.none}><p>{t('hc_none')}</p><button type="button" className={styles.send} onClick={write}>{t('hc_write')}</button></div>
          : <>
              <div className={styles.card}><TalkRows rows={page.items} onOpen={(r) => void nav.push('help_talk', { id: r.id })} /></div>
              {page.next && <button type="button" className={`${styles.quiet} ${styles.middle}`} disabled={more} onClick={() => void loadMore()}>{t('fr_more')}</button>}
            </>}
      </div>
    </Scaffold>
  );
}
