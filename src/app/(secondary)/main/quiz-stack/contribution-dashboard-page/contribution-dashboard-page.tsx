'use client';

import { useCallback, useEffect } from 'react';
import { useNav, usePageLifecycle, Scaffold } from '@academix-admin/navigation-stack';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { recheck } from '@/lib/stacks/effects';
import { TipIcon } from '@/components/Icons/Icons';
import FeedScene from '@/components/FeedScene/FeedScene';
import { displayRoleName } from '@/utils/roleLadder';
import { topicScene } from '@/lib/feed/topic-scene';
import cols from '@/styles/page-columns.module.css';
import flow from '../creator-flow.module.css';
import { EarningsPanel, WorkPanel, coins, questionText, type Earnings, type Work } from './earnings-work';
import { jobsFor, kindOf, writesQuestions, type Job } from './contribute-kinds';
import styles from './contribution-dashboard-page.module.css';

/**
 * Contribute (owner, 27 Dec 2026): what your work paid on a moving picture, what your kind of role does next as picture tiles
 * (contribute-kinds.ts: a teacher's classes, a parent's family, a translator's questions), then how the work is doing and where the money came from. Three server reads for the caller, no user id sent: what the role may do
 * (`get_role_dashboard`), `get_my_work`, `get_my_earnings`. Each shows what is held at once and is read again behind it.
 */
type Role = { roles_checker: string; roles_can_contribute: boolean; roles_can_review: boolean; review_queue: number; translations_waiting?: number };

function useMine<T>(fn: string, args: Record<string, unknown>, key: string, on: boolean, deps: unknown[]) {
  const [held, demand] = useDemandState<{ data: T | null; failed: boolean }>({ data: null, failed: false }, { key, persist: true, scope: 'secondary_flow', deps });
  const load = useCallback(() => {
    if (!on) return;
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc(fn, args);
      set(error || !data ? { data: get().data, failed: true } : { data: data as T, failed: false });
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps -- args are the same for a key
  }, [demand, fn, on]);
  useEffect(() => { load(); }, [load]);
  const again = useCallback(() => { StateStack.core.resetDemand('secondary_flow', key); load(); }, [key, load]);
  return { data: held.data, failed: held.failed, again };
}

export default function ContributionDashboardPage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('page_title_contribution_dashboard'));

  const me = userData?.usersId ?? '', on = !!me;
  const role = useMine<Role>('get_role_dashboard', { p_locale: lang }, `contribute-role:${me}`, on, [lang, me]);
  const work = useMine<Work>('get_my_work', {}, `get_my_work:${me}`, on, [me]);
  const pay = useMine<Earnings>('get_my_earnings', { p_weeks: 12 }, `get_my_earnings:${me}`, on, [me]);
  usePageLifecycle(nav, { onResume: () => { if (me) recheck(`contribute-role:${me}`, `get_my_work:${me}`, `get_my_earnings:${me}`); } }, [me]);

  const may = role.data, can = !!may?.roles_can_contribute, checks = !!may?.roles_can_review;
  const kind = kindOf(may?.roles_checker ?? ''), writes = writesQuestions(may?.roles_checker ?? '', can), opens = can || checks;
  const jobs = may ? jobsFor(may.roles_checker, { writes: can, checks, translations: may.translations_waiting }) : [];
  const open: Record<Job, () => void> = {
    write: () => nav.push('creator_library', { pType: 'creator' }), post: () => nav.push('feed_make'), check: () => nav.push('reviewer_library', { pType: 'reviewer', reviewerTab: 'Approval.open' }),
    translate: () => nav.push('translate_page'), translations: () => nav.push('check_translations'), classes: () => nav.push('share_groups'), family: () => nav.push('share_groups'), team: () => nav.push('share_groups'), private: () => nav.push('share_maker'),
    page: () => nav.push('host_page', { hostId: me }), treat: () => nav.push('gift_codes'), credit: () => nav.push('gift_codes'), advertise: () => nav.push('my_adverts'),
  };
  // How a translated question pays: told to both sides, in the server's own number.
  const share = pay.data?.writer_share, split = share != null && (kind === 'translator' || writes) ? t(kind === 'translator' ? 'tr_pay' : 'cb_share', { p: String(share), q: String(100 - share) }) : null;
  const top = questionText(work.data?.top[0]?.text, lang), scene = top ? topicScene(top) : HERO[kind] ?? 'money';
  // Nothing earned yet: the work takes that side of a wide page.
  const paid = !pay.data || pay.data.total > 0;
  // A role whose work is elsewhere (a class, a family) sees this only once there is some.
  const doing = writes || checks || (work.data && work.data.made + work.data.answers > 0) ? <WorkPanel work={work.data} failed={work.failed} again={work.again} writes={writes || !!work.data?.made} checks={checks} /> : null;

  return (
    <Scaffold appBar={<div className={cols.appBar}><Header title={t('contribute_text')} theme={theme} onBack={() => nav.pop()} position="static" /></div>}>
      <div className={styles.page}>
        {!may ? (
          role.failed ? (
            <div className={flow.state}><p>{t('cb_load_failed')}</p><button type="button" className={flow.quiet} onClick={role.again}>{t('try_again')}</button></div>
          ) : (
            <div className={styles.waits} aria-hidden="true"><div className={styles.waitHero} /><div className={styles.tiles}><div className={styles.wait} /><div className={styles.wait} /></div></div>
          )
        ) : !opens ? (
          <div className={flow.state}>
            <div className={styles.lockedPicture} aria-hidden="true"><FeedScene scene="words" live still /></div>
            <h2 className={styles.lockedTitle}>{t('contribution_locked_title')}</h2>
            <p>{t('contribution_locked_sub')}</p>
          </div>
        ) : (
          <div className={cols.cols}>
            <div className={cols.lead}>
              <section className={styles.hero} aria-label={t('earn_title')}>
                <div className={styles.heroPicture} aria-hidden="true"><FeedScene scene={scene} live still /></div>
                <span className={styles.role}>{roleName(may.roles_checker, lang)}</span>
                {pay.data && pay.data.total > 0 ? (
                  <div className={styles.heroWords}>
                    <span>{t('earn_this_month')}</span>
                    <b>{coins(pay.data.month, lang)} <small>{t('vtx_coins')}</small></b>
                    <span>{t('cb_in_all', { n: coins(pay.data.total, lang) })}</span>
                  </div>
                ) : (
                  <div className={styles.heroWords}><b className={styles.heroStart}>{t(kind === 'writer' ? 'cb_start' : `cb_s_${kind}`)}</b><span>{t(kind === 'writer' ? 'cb_start_note' : `cb_s_${kind}_note`)}</span></div>
                )}
              </section>

              <nav className={styles.tiles} aria-label={t('contribute_text')}>
                {jobs.map((j) => (
                  <Tile key={j} scene={LOOK[j][0]} title={t(LOOK[j][1])} onClick={open[j]}
                    note={j === 'check' ? t(may.review_queue ? 'cb_waiting' : 'cb_none_waiting', { n: coins(may.review_queue, lang) }) : j === 'translations' ? t('cb_waiting', { n: coins(may.translations_waiting ?? 0, lang) }) : t(`${LOOK[j][1]}_note`)} />
                ))}
              </nav>
              {split && <p className={styles.split}><TipIcon size={20} aria-hidden="true" />{split}</p>}
              {paid && doing}
            </div>
            {(paid || doing) && <div className={cols.rest}>{paid ? <EarningsPanel earnings={pay.data} failed={pay.failed} again={pay.again} /> : doing}</div>}
          </div>
        )}
      </div>
    </Scaffold>
  );
}

/** Each job's drawing and words (its note is the same key with _note). */
const LOOK: Record<Job, [scene: string, words: string]> = {
  write: ['words', 'cb_write'], post: ['music', 'cb_post'], check: ['science', 'review_queue_text'], translate: ['world', 'cb_translate'], translations: ['world', 'cb_translations'], classes: ['tech', 'cb_classes'], family: ['nature', 'cb_family'],
  team: ['nigeria', 'cb_team'], private: ['words', 'cb_private'], page: ['world', 'cb_page'], treat: ['food', 'cb_treat'], credit: ['money', 'cb_credit'], advertise: ['world', 'cb_ads'],
};
const HERO: Partial<Record<ReturnType<typeof kindOf>, string>> = { translator: 'words', teacher: 'science', parent: 'world', star: 'football', company: 'tech', school: 'science' };

function Tile({ scene, title, note, onClick }: { scene: string; title: string; note: string; onClick: () => void }) {
  return (
    <button type="button" className={styles.tile} onClick={onClick}>
      <span className={styles.tilePicture} aria-hidden="true"><FeedScene scene={scene} still /></span>
      <span className={styles.tileWords}><b>{title}</b><span>{note}</span></span>
    </button>
  );
}

/** "Roles.academix_reviewer" in words. A label only: what a role may do is the server's to say. */
const roleName = (checker: string, lang: string) => displayRoleName((checker.split('.').pop() ?? '').replaceAll('_', ' ').toUpperCase(), lang);
