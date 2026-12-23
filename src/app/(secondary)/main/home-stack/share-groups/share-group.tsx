'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useToast } from '@academix-admin/toast';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { shareService, quizUrl, type ShareGroup } from '@/lib/share/share-service';
import { dialogLayout } from '@/styles/dialog-layout';
import styles from './share-groups.module.css';

/**
 * One group (ACADEMIX_PLAN 5.4j): its quizzes (newest first: play, or what you scored) and the
 * leaderboard over all of them. The host also sees the join code, makes the next quiz for the group,
 * and can close the group; a member can leave. Arrives with the group's id only.
 */

const SCOPE = 'secondary_flow';
const time = (ms: number) => (ms < 60000 ? `${Math.round(ms / 100) / 10}s` : `${Math.floor(ms / 60000)}m ${Math.round((ms % 60000) / 1000)}s`);

export default function ShareGroupPage({ groupId }: { groupId: string }) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const toast = useToast();
  const key = `share-group:${groupId}`;
  const [group, demand] = useDemandState<ShareGroup | 'failed' | null>(null, { key, scope: SCOPE });
  const confirm = useDialog();
  const [busy, setBusy] = useState(false);
  nav.title(group && group !== 'failed' ? group.name : t('sg_title'));

  const load = useCallback(() => {
    demand(async ({ set }) => {
      const r = await shareService.group(groupId);
      set(r.ok && (r.data.status === 'Group.ok' || r.data.status === 'Group.not_member') ? r.data : 'failed');
    });
  }, [demand, groupId]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [load, key]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const g = group && group !== 'failed' ? group : null;

  const copy = async (text: string) => {
    try { await navigator.clipboard.writeText(text); toast.show({ id: 'sg-copied', tone: 'success', message: t('share_copied') }); } catch { /* no clipboard */ }
  };

  const leave = async () => {
    confirm.close();
    if (!g || busy) return;
    setBusy(true);
    await shareService.groupLeave(g.group_id);
    setBusy(false);
    StateStack.core.resetDemand(SCOPE, 'share-groups');
    nav.pop();
  };

  return (
    <Scaffold appBar={<Header title={g?.name ?? t('sg_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {group === null ? <div className={styles.skeleton} aria-hidden="true" />
          : group === 'failed' ? (
            <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
          ) : g!.status === 'Group.not_member' ? (
            <p className={styles.empty}>{t('sg_not_member', { name: g!.name })}</p>
          ) : (
            <>
              <section className={styles.headCard}>
                <span className={styles.headName}>{g!.name}</span>
                <span className={styles.meta}>
                  {[g!.members === 1 ? t('sg_members_one') : t('sg_members', { n: String(g!.members) }),
                    g!.mine ? t('sg_you_host') : t('sg_host', { who: g!.host?.users_username ?? '' })].join(' · ')}
                </span>
                {g!.mine && g!.code && (
                  <div className={styles.codeRow}>
                    <span className={styles.codeWords}>
                      <span className={styles.meta}>{t('sg_code_label')}</span>
                      <span className={styles.code}>{g!.code}</span>
                    </span>
                    <button type="button" className={styles.quiet} onClick={() => void copy(g!.code!)}>{t('sg_copy_code')}</button>
                  </div>
                )}
                {g!.mine && (
                  <button type="button" className={styles.primary} onClick={() => nav.push('share_maker', { groupId: g!.group_id, groupName: g!.name })}>
                    {t('sg_make_quiz')}
                  </button>
                )}
              </section>

              <section className={styles.section} aria-labelledby="sg-quizzes">
                <h2 id="sg-quizzes" className={styles.h2}>{t('sg_quizzes_title')}</h2>
                {g!.quizzes.length === 0 ? <p className={styles.empty}>{g!.mine ? t('sg_no_quizzes_host') : t('sg_no_quizzes')}</p> : (
                  <ul className={styles.list}>
                    {g!.quizzes.map((q) => (
                      <li key={q.quiz_id} className={styles.quizRow}>
                        <span className={styles.words}>
                          <span className={styles.name}>{q.title}</span>
                          <span className={styles.meta}>
                            {[q.plays === 1 ? t('sg_plays_one') : t('sg_plays', { n: String(q.plays) }), q.status === 'closed' ? t('sg_closed') : null].filter(Boolean).join(' · ')}
                          </span>
                        </span>
                        {g!.mine ? (
                          <button type="button" className={styles.quiet} onClick={() => void copy(quizUrl(q.code))}>{t('share_copy_link')}</button>
                        ) : (
                          <a className={q.played ? styles.quiet : styles.inlineLink} href={`/q/${q.code}`}>{q.played ? t('sg_see_board') : t('sg_play')}</a>
                        )}
                      </li>
                    ))}
                  </ul>
                )}
              </section>

              <section className={styles.section} aria-labelledby="sg-board">
                <h2 id="sg-board" className={styles.h2}>{t('sg_board')}</h2>
                {g!.leaderboard.length === 0 ? <p className={styles.empty}>{t('sg_board_empty')}</p> : (
                  <ol className={styles.list}>
                    {g!.leaderboard.map((r) => (
                      <li key={`${r.rank}-${r.name}`} className={r.you ? `${styles.boardRow} ${styles.boardYou}` : styles.boardRow}>
                        <span className={styles.rank}>{r.rank}</span>
                        <span className={styles.words}>
                          <span className={styles.name}>{r.you ? t('qr_you') : r.name}</span>
                          <span className={styles.meta}>{(r.played === 1 ? t('sg_played_one') : t('sg_played', { n: String(r.played) }))} · {time(r.ms)}</span>
                        </span>
                        <span className={styles.score}>{t('sg_right', { n: String(r.right) })}</span>
                      </li>
                    ))}
                  </ol>
                )}
              </section>

              <button type="button" className={styles.danger} onClick={() => confirm.open()} disabled={busy}>{g!.mine ? t('sg_close') : t('sg_leave')}</button>
            </>
          )}
      </div>
      <confirm.DialogViewer
        historyRoute="share-group-leave"
        title={g?.mine ? t('sg_close') : t('sg_leave')}
        message={g?.mine ? t('sg_close_body') : t('sg_leave_body')}
        buttons={[
          { text: t('cancel_text'), variant: 'secondary', onClick: () => confirm.close() },
          { text: g?.mine ? t('sg_close') : t('sg_leave'), variant: 'danger', onClick: () => void leave() },
        ]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </Scaffold>
  );
}
