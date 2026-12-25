'use client';

import { withRef } from '@/lib/share/share-link';
import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { Avatar } from '@academix-admin/avatar';
import { useToast } from '@academix-admin/toast';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import Seal, { type SealKind } from '@/components/Seal/Seal';
import FeedQuizRow from '@/components/FeedQuizRow/FeedQuizRow';
import { useFeedList } from '@/lib/stacks/feed-stack';
import styles from './host-page.module.css';

/**
 * A host's page (ACADEMIX_PLAN 5.4j steps 3-4, owner 23 Dec 2026: "owning a topic... the badge"): who they
 * are, followers and Follow, their badges, and their topics (each opens Choose how to play; Share sends
 * the topic's free practice link). Badges come from their record on the server (`host_page`).
 */

type Topic = { topics_id: string; topics_identity: string; topics_image: string | null; questions: number; practice: number };
type Host = {
  status: string; you: boolean; seal?: SealKind; followers: number; you_follow: boolean; approved_questions: number; plays: number;
  host: { users_id: string; users_names?: string; users_username?: string; users_image?: string | null } | null;
  topics: Topic[]; badges: string[];
};
const SCOPE = 'secondary_flow';

export default function HostPage({ hostId }: { hostId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const toast = useToast();
  const key = `host-page:${hostId}`;
  const [host, demand, setHost] = useDemandState<Host | 'failed' | null>(null, { key, scope: SCOPE, deps: [lang] });
  const [busy, setBusy] = useState(false);
  // Their quizzes in the feed (Part XI); nothing shows where there is no feed yet.
  const { list: quizzes, more } = useFeedList(lang, 'maker', hostId, Boolean(userData));
  const h = host && host !== 'failed' ? host : null;
  nav.title(h?.host?.users_username ?? t('hp_title'));

  const load = useCallback(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('host_page', { p_locale: lang, p_host_id: hostId });
      set(!error && data?.status === 'Host.ok' ? (data as Host) : 'failed');
    });
  }, [demand, lang, hostId]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [load, key]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const follow = async () => {
    if (!h || busy) return;
    setBusy(true);
    const { data } = await supabaseBrowser.rpc('change_creator_follow_status', { p_creator_id: hostId });
    setBusy(false);
    const on = data?.status === 'FollowStatus.followed';
    if (data?.status) setHost((p) => (p && p !== 'failed' ? { ...p, you_follow: on, followers: Math.max(0, p.followers + (on ? 1 : -1)) } : p));
  };

  const share = async (topic: Topic) => {
    const url = withRef(`${window.location.origin}/practise/${topic.topics_id}`, h?.host?.users_username);
    try {
      if (navigator.share) await navigator.share({ title: topic.topics_identity, url });
      else { await navigator.clipboard.writeText(url); toast.show({ id: 'hp-copied', tone: 'success', message: t('share_copied') }); }
    } catch { /* dismissed */ }
  };

  const name = h?.host?.users_names || h?.host?.users_username || '';
  return (
    <Scaffold appBar={<Header title={h?.host?.users_username ?? t('hp_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {host === null ? <div className={styles.skeleton} aria-hidden="true" />
          : host === 'failed' ? (
            <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
          ) : (
            <>
              <section className={styles.head}>
                <Avatar src={h!.host?.users_image} name={name} size={72} alt="" />
                <div className={styles.headWords}>
                  <h1 className={styles.name}>{name} <Seal kind={h!.seal} size={22} /></h1>
                  {h!.host?.users_username && <span className={styles.meta}>{h!.host.users_username}</span>}
                  <span className={styles.meta}>
                    {[h!.followers === 1 ? t('hp_followers_one') : t('hp_followers', { n: h!.followers.toLocaleString(lang) }),
                      t('hp_questions', { n: h!.approved_questions.toLocaleString(lang) })].join(' · ')}
                  </span>
                </div>
              </section>
              {h!.seal && <p className={styles.sealed}>{t(h!.seal === 'person' ? 'vf_person_body' : 'vf_business_body')}</p>}
              {!h!.you && (
                <button type="button" className={h!.you_follow ? styles.following : styles.follow} onClick={() => void follow()} disabled={busy} aria-pressed={h!.you_follow}>
                  {h!.you_follow ? t('qd_following') : t('hp_follow')}
                </button>
              )}

              {h!.badges.length > 0 && (
                <section className={styles.section} aria-labelledby="hp-badges">
                  <h2 id="hp-badges" className={styles.h2}>{t('hp_badges')}</h2>
                  <ul className={styles.badges}>
                    {h!.badges.map((b) => (
                      <li key={b} className={styles.badge}>
                        <span className={styles.badgeName}>{t(`hp_${b.replace('Badge.', '')}`)}</span>
                        <span className={styles.badgeBody}>{t(`hp_${b.replace('Badge.', '')}_body`)}</span>
                      </li>
                    ))}
                  </ul>
                </section>
              )}

              {(quizzes.data?.quizzes.length ?? 0) > 0 && (
                <section className={styles.section} aria-labelledby="hp-quizzes">
                  <h2 id="hp-quizzes" className={styles.h2}>{t('fd_quizzes')}</h2>
                  <div>{quizzes.data!.quizzes.map((q) => <FeedQuizRow key={q.id} quiz={q} onOpen={() => nav.push('feed_play', { quizId: q.id })} />)}</div>
                  {quizzes.data!.before && <button type="button" className={styles.quiet} onClick={() => void more()}>{t('share_comments_more')}</button>}
                </section>
              )}

              <section className={styles.section} aria-labelledby="hp-topics">
                <h2 id="hp-topics" className={styles.h2}>{t('hp_topics')}</h2>
                {h!.topics.length === 0 ? <p className={styles.empty}>{t('hp_no_topics')}</p> : (
                  <ul className={styles.list}>
                    {h!.topics.map((tp) => (
                      <li key={tp.topics_id} className={styles.row}>
                        <button type="button" className={styles.rowMain} onClick={() => nav.push('quiz_challenge', { topicsId: tp.topics_id, pType: 'host' })}>
                          <Avatar src={tp.topics_image} name={tp.topics_identity} size={44} shape="rounded" alt="" />
                          <span className={styles.words}>
                            <span className={styles.rowTitle}>{tp.topics_identity}</span>
                            <span className={styles.meta}>{t('hp_topic_line', { n: String(tp.questions) })}</span>
                          </span>
                        </button>
                        {tp.practice >= 3 && <button type="button" className={styles.quiet} onClick={() => void share(tp)}>{t('pp_share')}</button>}
                      </li>
                    ))}
                  </ul>
                )}
              </section>
            </>
          )}
      </div>
    </Scaffold>
  );
}
