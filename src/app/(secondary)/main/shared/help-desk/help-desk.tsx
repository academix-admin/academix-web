'use client';

import { useEffect, useRef, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { ChoiceChips } from '@academix-admin/forms';
import { Avatar } from '@academix-admin/avatar';
import KindTile from '@/components/Help/KindTile';
import PageLoading from '@/components/Skeleton/PageLoading';
import { FindIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { helpService, type DeskState } from '@/lib/help/help-service';
import { useDesk, useHelpMe } from '@/lib/stacks/help-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { momentWords } from '@/utils/moment-words';
import ads from '../ads/ads.module.css';
import DeskTalk from './desk-talk';
import styles from '@/components/Help/Help.module.css';

/**
 * Where the help team answers (administrators, and the agents they choose; the server checks every read). Who has waited longest comes
 * first, and new messages arrive by themselves. Wide, the talk stands beside the list; on a phone it opens over it.
 */
export default function HelpDeskPage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('hd_title'));
  const [which, setWhich] = useState<DeskState>('open'), [text, setText] = useState(''), [find, setFind] = useState(''), [id, setId] = useState<string | null>(null);
  useEffect(() => { const w = setTimeout(() => setFind(text.trim()), 350); return () => clearTimeout(w); }, [text]);
  const { page, waiting, mine, status, up, more, reload, loadMore } = useDesk(which, find), { me, duty, reload: again } = useHelpMe(userData?.usersId);
  usePageLifecycle(nav, { onResume: () => { reload(); again(); void helpService.duty(); } }, [reload, again]);
  // Opened or used: "I am here".
  useEffect(() => { void helpService.duty(); }, [which, id]);
  const side = useRef<HTMLDivElement>(null);
  const open = (x: string) => { if (side.current && getComputedStyle(side.current).display !== 'none') setId(x); else void nav.push('help_desk_talk', { id: x }); };
  return (
    <Scaffold bodyClassName={styles.fill} bodyStyle={{ overflowY: 'hidden' }} appBar={<Header title={t('hd_title')} theme={theme} onBack={() => void nav.pop()} position="static" rightContent={me?.admin ? <button type="button" className={styles.link} onClick={() => void nav.push('help_team')}>{t('hd_team')}</button> : undefined} />}>
      <div className={styles.desk}>
        <div className={styles.deskList}>
          {status === 'denied' ? <p className={styles.none}>{t('hd_denied')}</p> : <>
            <div className={styles.tools}>
              {me?.listed && <div className={styles.line}><span>{t(me.duty ? 'hd_on_duty' : 'hd_off_duty')}</span><button type="button" className={`${styles.quiet} ${styles.push}`} aria-pressed={me.duty} onClick={() => void duty(!me.duty)}>{t(me.duty ? 'hd_go_off' : 'hd_go_on')}</button></div>}
              <label className={styles.find} style={{ margin: 0 }}><FindIcon size={22} /><input type="search" value={text} maxLength={40} placeholder={t('hd_find')} aria-label={t('hd_find')} onChange={(e) => setText(e.target.value)} /></label>
              {!find && <ChoiceChips<DeskState> ariaLabel={t('hd_title')} value={which} onChange={setWhich} classNames={{ root: ads.chipsRoot, group: ads.chips, chip: ads.chip, chipSelected: ads.chipOn }}
                options={[{ value: 'open', label: `${t('hc_waiting')}${waiting ? ` (${waiting})` : ''}` }, { value: 'mine', label: `${t('hd_mine')}${mine ? ` (${mine})` : ''}` }, { value: 'done', label: t('hc_settled') }]} />}
            </div>
            {!up && <p className={styles.paused} role="status">{t('hc_paused')}</p>}
            {status === 'loading' ? <div className={styles.page}><PageLoading card rows={4} onRetry={reload} /></div>
              : status === 'failed' ? <div className={styles.none}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
              : !page?.items.length ? <p className={styles.none}>{t(find ? 'hd_not_found' : which === 'open' ? 'hd_none_open' : which === 'mine' ? 'hd_none_mine' : 'hd_none_done')}</p> : <>
                <ul className={styles.rows} style={{ marginTop: 8 }}>
                  {page.items.map((r) => (
                    <li key={r.id}><button type="button" className={styles.row} data-on={r.id === id} onClick={() => open(r.id)}>
                      {r.from ? <Avatar src={r.from.image} name={r.from.name} size={40} alt="" /> : <KindTile kind={r.kind} />}
                      <span className={styles.talkRow} data-new={r.state === 'open'}><b><span>{r.from?.name ?? t('hd_visitor')}</span><small>{momentWords(r.state === 'open' ? r.waits : r.at, lang)}</small></b><p>{r.last?.body || t('hc_a_picture')}</p></span>
                      <span className={styles.state} style={{ flex: '0 0 auto' }} data-on={!!r.taken?.me}>{r.taken ? (r.taken.me ? t('hd_yours') : r.taken.name) : t(`hc_${r.kind}_short`)}</span>
                    </button></li>
                  ))}
                </ul>
                {page.next && <div className={styles.none}><button type="button" className={styles.quiet} disabled={more} onClick={() => void loadMore()}>{t('fr_more')}</button></div>}
              </>}
          </>}
        </div>
        <div ref={side} className={styles.deskTalk}>{id ? <DeskTalk key={id} id={id} usersId={userData?.usersId ?? ''} /> : <p className={styles.none} style={{ margin: 'auto' }}>{t('hd_pick')}</p>}</div>
      </div>
    </Scaffold>
  );
}
