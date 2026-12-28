'use client';

import { getSiteUrl } from '@/lib/site-url';
import { withRef } from '@/lib/share/share-link';
import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { Avatar } from '@academix-admin/avatar';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { shareService, type ShareGroupItem } from '@/lib/share/share-service';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import styles from './share-groups.module.css';
import { groupMade, keepHeld } from '@/lib/stacks/effects';

/**
 * Groups (ACADEMIX_PLAN 5.4j, owner 23 Dec 2026): a teacher's class, a church fellowship, friends. The
 * groups you run and the ones you are in; make one (a name, Create inside the field); join one with its
 * code. Players never pay; a group's quizzes and leaderboard are on its own page. Opening a group's quiz
 * link also joins you, so hosts usually just share the quiz link.
 */

const KEY = 'share-groups';
const SCOPE = 'secondary_flow';

export default function ShareGroups() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('sg_title'));
  const [groups, demand] = useDemandState<ShareGroupItem[] | 'failed' | null>(null, { key: KEY, scope: SCOPE });
  const [name, setName] = useState('');
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState<'create' | 'join' | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const r = await shareService.myGroups();
      if (!r.ok) { set(keepHeld(get())); return; }
      set(r.data.status === 'Group.list' ? r.data.groups : 'failed');
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, KEY); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const create = async () => {
    setMessage(null);
    if (busy || name.trim().length < 3) { setMessage(t('sg_name_length')); return; }
    setBusy('create');
    const r = await shareService.groupCreate(name.trim());
    setBusy(null);
    const s = r.ok ? r.data.status : 'error';
    if (s === 'Group.created' && r.ok) {
      groupMade({ group_id: String(r.data.group_id), name: name.trim(), code: r.data.code ?? null }, userData ? { users_names: userData.usersNames, users_username: userData.usersUsername, users_image: userData.usersImage } : null);
      setName(''); nav.push('share_group', { groupId: r.data.group_id }); return; }
    setMessage(t(s === 'Group.limit' ? 'sg_limit' : s === 'Group.name_length' ? 'sg_name_length' : 'sg_failed'));
  };

  const join = async () => {
    setMessage(null);
    if (busy || !code.trim()) return;
    setBusy('join');
    const r = await shareService.groupJoin(code.trim());
    setBusy(null);
    const s = r.ok ? r.data.status : 'error';
    if ((s === 'Group.joined' || s === 'Group.already' || s === 'Group.owner') && r.ok) { setCode(''); reload(); nav.push('share_group', { groupId: r.data.group_id }); return; }
    setMessage(t(s === 'Group.not_found' ? 'sg_not_found' : 'sg_failed'));
  };

  const list = Array.isArray(groups) ? groups : [];
  const row = (g: ShareGroupItem) => (
    <li key={g.group_id}>
      <button type="button" className={styles.row} onClick={() => nav.push('share_group', { groupId: g.group_id })}>
        <Avatar name={g.name} size={44} shape="rounded" alt="" />
        <span className={styles.words}>
          <span className={styles.name}>{g.name}</span>
          <span className={styles.meta}>
            {[g.members === 1 ? t('sg_members_one') : t('sg_members', { n: String(g.members) }),
              g.quizzes === 1 ? t('sg_quizzes_one') : t('sg_quizzes', { n: String(g.quizzes) }),
              g.mine ? t('sg_you_host') : t('sg_host', { who: g.host?.users_username ?? '' })].join(' · ')}
          </span>
        </span>
        <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true" className={styles.go}><path d="M9 6l6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </button>
    </li>
  );

  return (
    <Scaffold appBar={<Header title={t('sg_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <p className={styles.lead}>{t('sg_lead')}</p>
        {/* Owner, 23 Dec: pass Groups to a teacher or leader; they start at once, no account needed. */}
        <button type="button" className={styles.quiet} onClick={async () => {
          const url = withRef(`${getSiteUrl()}/try/group`, userData?.usersUsername);
          try {
            if (navigator.share) await navigator.share({ title: t('tg_title'), text: t('sg_share_text'), url });
            else { await navigator.clipboard.writeText(url); setMessage(t('share_copied')); }
          } catch { /* dismissed */ }
        }}>{t('sg_share_feature')}</button>
        <form onSubmit={(e) => { e.preventDefault(); void create(); }}>
          <TextInput id="sg-name" name="sg-name" label={t('sg_new')} hint={t('sg_new_hint')} value={name} onChange={setName} maxLength={60}
            classNames={authFieldClasses('default')}
            suffix={<button type="submit" className={styles.inline} disabled={busy !== null}>{busy === 'create' ? t('sg_creating') : t('sg_create')}</button>} />
        </form>
        <form onSubmit={(e) => { e.preventDefault(); void join(); }}>
          <TextInput id="sg-code" name="sg-code" label={t('sg_join')} hint={t('sg_join_hint')} value={code} onChange={(v) => setCode(v.toLowerCase())} maxLength={12}
            classNames={authFieldClasses('default')}
            suffix={<button type="submit" className={styles.inline} disabled={busy !== null || !code.trim()}>{busy === 'join' ? t('sg_joining') : t('sg_join_button')}</button>} />
        </form>
        {message && <p className={styles.problem} role="alert">{message}</p>}

        {groups === null ? <div className={styles.skeleton} aria-hidden="true" />
          : groups === 'failed' ? (
            <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
          ) : list.length === 0 ? <p className={styles.empty}>{t('sg_empty')}</p> : (
            <>
              {list.some((g) => g.mine) && (
                <section className={styles.section} aria-labelledby="sg-run">
                  <h2 id="sg-run" className={styles.h2}>{t('sg_run')}</h2>
                  <ul className={styles.list}>{list.filter((g) => g.mine).map(row)}</ul>
                </section>
              )}
              {list.some((g) => !g.mine) && (
                <section className={styles.section} aria-labelledby="sg-in">
                  <h2 id="sg-in" className={styles.h2}>{t('sg_in')}</h2>
                  <ul className={styles.list}>{list.filter((g) => !g.mine).map(row)}</ul>
                </section>
              )}
            </>
          )}
      </div>
    </Scaffold>
  );
}
