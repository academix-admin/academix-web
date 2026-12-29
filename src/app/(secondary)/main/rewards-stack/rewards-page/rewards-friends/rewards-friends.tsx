'use client';

import { Avatar as PersonAvatar } from '@academix-admin/avatar';
import { useNavSection } from '@academix-admin/navigation-stack';
import { useCallback, useEffect, useState } from 'react';
import { useDialog } from '@academix-admin/dialog-viewer';
import { SearchViewer, useSearchController, type SearchResult } from '@academix-admin/search-viewer';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useFriends } from '@/lib/stacks/friends-stack';
import { friendErrorKey, friendsService, type Friend, type FriendTab } from '@/lib/friends/friends-service';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';
import type { ComponentStateProps } from '@/hooks/use-component-state';
import PageLoading from '@/components/Skeleton/PageLoading';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import actions from '@/styles/actions.module.css';
import { dialogLayout } from '@/styles/dialog-layout';
import bright from '@/styles/bright.module.css';
import styles from './rewards-friends.module.css';
import { inviteUrl } from '@/lib/share/share-link';
import { friendMoved } from '@/lib/stacks/effects';

const TABS: FriendTab[] = ['friends', 'requests', 'suggested'];
const TAB_KEY: Record<FriendTab, string> = { friends: 'fr_tab_friends', requests: 'fr_tab_requests', suggested: 'fr_tab_suggested' };
const EMPTY_KEY: Record<FriendTab, string> = { friends: 'fr_empty_friends', requests: 'fr_empty_requests', suggested: 'fr_empty_suggested' };

/**
 * Friends on the Reward tab (ACADEMIX_PLAN Part VIII growth; _friends_01): two-way friends, seen by
 * both people. An invite card on top (your link, which starts a friend's sign-up with you as who
 * invited them, and how inviting pays), then three lists: Friends, Requests (waiting on you first) and
 * Played your quiz (people to add). Each person says in words how you are connected. Remove asks
 * first, and never undoes an invite. Re-read on return and after every action; nothing polls.
 */
export default function RewardsFriends({ onStateChange }: ComponentStateProps) {
  const { t, lang } = useLanguage();
  const { theme } = useTheme();
  const { userData } = useUserData();
  const usersId = userData?.usersId;
  const username = userData?.usersUsername ?? '';
  const [tab, setTab] = useState<FriendTab>('friends');
  // Home's Invite lands here (navigation-stack sections, 1.14.0).
  const sectionRef = useNavSection<HTMLElement>('friends');
  const { friends, reload, loadMore } = useFriends(tab, usersId);
  const counts = friends.data?.counts;
  const rows = friends.data?.rows ?? [];
  const [busy, setBusy] = useState<string | null>(null);
  const { showToast, ToastComponent } = useTopViewer();
  const removeDialog = useDialog();
  const [pendingRemove, setPendingRemove] = useState<Friend | null>(null);
  const howDialog = useDialog();
  const [searchId, searchOps, isSearchOpen] = useSearchController();
  const [searchResults, setSearchResults] = useState<SearchResult<Friend>[]>([]);

  // The section always has something to show (the invite card), so the page never reads it as empty.
  useEffect(() => {
    onStateChange?.(friends.data ? 'data' : friends.error ? 'error' : 'loading');
  }, [friends.data, friends.error, onStateChange]);

  // Back to the front: re-read.
  useEffect(() => {
    const onVisible = () => { if (document.visibilityState === 'visible') reload(); };
    document.addEventListener('visibilitychange', onVisible);
    return () => document.removeEventListener('visibilitychange', onVisible);
  }, [reload]);

  const act = async (f: Friend, run: () => Promise<{ ok: boolean; error?: string }>, to: 'asked' | 'friends' | 'gone', done?: string) => {
    setBusy(f.users_id);
    const r = await run();
    setBusy(null);
    if (!r.ok) { showToast(t(friendErrorKey((r as { error: string }).error)), 'error'); return; }
    if (done) showToast(t(done, { name: f.names }), 'success');
    if (usersId) friendMoved(usersId, f, to);
  };

  const confirmRemove = (f: Friend) => {
    removeDialog.open(<p className={styles.dialogText}>{t('fr_remove_body')}</p>);
    setPendingRemove(f);
  };

  const share = async () => {
    const url = inviteUrl(username);
    if (navigator.share) {
      try { await navigator.share({ title: 'Academix', text: t('fr_share_text'), url }); } catch { /* closed */ }
      return;
    }
    await copyToClipboard(url);
    showToast(t('fr_link_copied'), 'success');
  };

  const queryFriends = useCallback(async (cursor: { at: string; id: string } | undefined, text: string) => {
    if (text.trim() && !cursor) {
      // A name is looked for everywhere: a friend, someone who asked, or someone to add, whichever tab is open.
      const all = await Promise.all([tab, ...TABS.filter((x) => x !== tab)].map((x) => friendsService.list(x, null, text)));
      if (all.every((r) => !r.ok)) throw new Error('friends_list');
      const seen = new Set<string>();
      return { data: all.flatMap((r) => (r.ok ? r.data.rows : [])).filter((f) => !seen.has(f.users_id) && Boolean(seen.add(f.users_id))) };
    }
    const r = await friendsService.list(tab, cursor ?? null, text);
    if (!r.ok) throw new Error('friends_list');
    const last = r.data.rows[r.data.rows.length - 1];
    return { data: r.data.rows, cursor: r.data.more && last ? { at: last.at, id: last.users_id } : undefined };
  }, [tab]);

  const person = (f: Friend, inSearch = false) => (
    <FriendRow
      key={`${inSearch ? 's' : 'l'}-${f.users_id}`}
      f={f}
      lang={lang}
      busy={busy === f.users_id}
      onAdd={() => act(f, () => friendsService.request(f.users_id), 'asked', 'fr_sent_toast')}
      onAccept={() => act(f, () => friendsService.respond(f.users_id, true), 'friends', 'fr_accepted_toast')}
      onDecline={() => act(f, () => friendsService.respond(f.users_id, false), 'gone')}
      onCancel={() => act(f, () => friendsService.remove(f.users_id), 'gone')}
      onRemove={() => confirmRemove(f)}
    />
  );

  return (
    <section ref={sectionRef} className={styles.section} aria-labelledby="friends-title" style={{ scrollMarginTop: 16 }}>
      <ToastComponent />
      <div className={styles.head}>
        <h2 id="friends-title" className={styles.title}>{t('friends_text')}</h2>
        <button type="button" className={styles.iconButton} onClick={() => searchOps.open()} aria-label={t('search_by_name_or_username')}>
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true">
            <circle cx="11" cy="11" r="7" /><path d="m20 20-3.5-3.5" />
          </svg>
        </button>
      </div>

      {/* The invite: the one thing on this section that grows the app. */}
      <div className={`${styles.invite} ${bright.blue}`}>
        <p className={styles.inviteTitle}>{t('fr_invite_title')}</p>
        <p className={styles.inviteBody}>{t('fr_invite_body')}</p>
        {counts && typeof counts.earned_total === 'number' && (
          <dl className={styles.earnings}>
            <div><dt>{t('fr_earned_month')}</dt><dd>{money(counts.earned_month ?? 0)}</dd></div>
            <div><dt>{t('fr_earned_total')}</dt><dd>{money(counts.earned_total)}</dd></div>
            <div><dt>{t('fr_credit_total')}</dt><dd>{money(counts.credit_total ?? 0)}</dd></div>
          </dl>
        )}
        <div className={styles.linkBox}>
          <span className={styles.link}>{username ? inviteUrl(username).replace(/^https?:\/\//, '') : ''}</span>
          <button
            type="button"
            className={styles.linkCopy}
            onClick={async () => { await copyToClipboard(inviteUrl(username)); showToast(t('fr_link_copied'), 'success'); }}
          >
            {t('fr_copy_link')}
          </button>
        </div>
        <div className={styles.inviteActions}>
          <button type="button" className={actions.primary} onClick={share}>{t('fr_share')}</button>
          <a
            className={actions.secondary}
            href={`https://wa.me/?text=${encodeURIComponent(`${t('fr_share_text')} ${inviteUrl(username)}`)}`}
            target="_blank"
            rel="noopener noreferrer"
          >
            {t('fr_whatsapp')}
          </a>
        </div>
        <button type="button" className={actions.link} onClick={() => howDialog.open(<HowInviting />)}>{t('fr_how')}</button>
      </div>

      <div className={styles.tabs} role="tablist" aria-label={t('friends_text')}>
        {TABS.map((k) => (
          <button
            key={k}
            type="button"
            role="tab"
            aria-selected={tab === k}
            className={tab === k ? `${styles.tab} ${styles.tabOn}` : styles.tab}
            onClick={() => setTab(k)}
          >
            {t(TAB_KEY[k])}
            {k === 'friends' && counts ? <span className={styles.count}>{counts.friends}</span> : null}
            {k === 'requests' && counts && counts.requests > 0 ? <span className={styles.badge}>{counts.requests}</span> : null}
          </button>
        ))}
      </div>

      {rows.length > 0 ? (
        <ul className={styles.list}>{rows.map((f) => <li key={f.users_id}>{person(f)}</li>)}</ul>
      ) : friends.loading && !friends.data ? (
        <p className={styles.note}>{t('loading')}</p>
      ) : friends.error && !friends.data ? (
        <div className={styles.note}>
          {t('error_occurred')}{' '}
          <button type="button" className={actions.link} onClick={reload}>{t('try_again')}</button>
        </div>
      ) : (
        <p className={styles.note}>{t(EMPTY_KEY[tab])}</p>
      )}
      {friends.data?.more && (
        <button type="button" className={actions.link} onClick={loadMore}>{t('fr_more')}</button>
      )}

      <removeDialog.DialogViewer
        historyRoute="friends-remove"
        title={pendingRemove ? t('fr_remove_title', { name: pendingRemove.names }) : ''}
        buttons={[
          { text: t('fr_cancel_text'), variant: 'secondary', onClick: () => removeDialog.close() },
          {
            text: t('fr_remove'),
            variant: 'danger',
            onClick: () => {
              const f = pendingRemove;
              removeDialog.close();
              if (f) void act(f, () => friendsService.remove(f.users_id), 'gone');
            },
          },
        ]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={dialogLayout}
      />
      <howDialog.DialogViewer
        historyRoute="friends-how"
        title={t('fr_how')}
        buttons={[{ text: t('close_text'), variant: 'secondary', onClick: () => howDialog.close() }]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={dialogLayout}
      />

      <SearchViewer<Friend, { at: string; id: string }>
        historyRoute="search:friends"
        id={searchId}
        isOpen={isSearchOpen}
        onClose={searchOps.close}
        debounceMs={350}
        onInitialData={(text) => {
          if (!text) return rows;
          const q = text.toLowerCase();
          return rows.filter((f) => f.names.toLowerCase().includes(q) || f.username.toLowerCase().includes(q));
        }}
        localDataDeps={[rows]}
        queryData={queryFriends}
        onRemoveDuplicateBy={(f) => f.users_id}
        searchProp={{
          text: t('search_by_name_or_username'),
          textColor: theme === 'light' ? '#000' : '#fff',
          autoFocus: true,
          background: theme === 'light' ? '#f5f5f5' : '#272727',
          padding: { l: '4px', r: '4px', t: '0px', b: '0px' },
        }}
        loadingProp={{ view: <PageLoading /> }}
        noResultProp={{ view: <NoResultsView text={t('no_friends_found')} /> }}
        errorProp={{ view: <ErrorView text={t('error_occurred')} /> }}
        layoutProp={{ gapBetweenSearchAndContent: '16px', searchBackground: 'var(--bg)', maxWidth: '800px' }}
        childrenDirection="vertical"
        zIndex={1000}
        onResult={setSearchResults}
      >
        <ul className={`${styles.list} ${styles.searchList}`}>
          {searchResults.map((r) => <li key={r.data.users_id}>{person(r.data, true)}</li>)}
        </ul>
      </SearchViewer>
    </section>
  );
}

/** Coins as the app writes them: whole when whole, else two places. */
function money(n: number): string {
  return Number.isInteger(n) ? n.toLocaleString() : n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}

/** How inviting works, in plain words. The numbers are the server's rules (_invite_rules, 21 Dec). */
function HowInviting() {
  const { t } = useLanguage();
  return (
    <div className={styles.howWrap}>
      <ol className={styles.how}>
        <li>{t('fr_how_1')}</li>
        <li>{t('fr_how_2', { each: '50' })}</li>
        <li>{t('fr_how_3', { rate: '10%', cap: '300' })}</li>
        <li>{t('fr_how_4', { share: '15%' })}</li>
      </ol>
      <p className={styles.howNote}>{t('fr_how_note', { days: '7' })}</p>
    </div>
  );
}

function FriendRow({
  f, lang, busy, onAdd, onAccept, onDecline, onCancel, onRemove,
}: {
  f: Friend; lang: string; busy: boolean;
  onAdd: () => void; onAccept: () => void; onDecline: () => void; onCancel: () => void; onRemove: () => void;
}) {
  const { t } = useLanguage();
  const since = f.since ? new Date(f.since).toLocaleDateString(lang, { day: 'numeric', month: 'short', year: 'numeric' }) : null;
  const lines: string[] = [];
  let steps: string | null = null;
  if (f.invited_by_me && typeof f.earned === 'number') {
    // _invite_01: what their games have earned you, and their first steps.
    lines.push(f.earned > 0 ? t('fr_invited_earning', { amount: money(f.earned) }) : t('fr_invited_none'));
    steps = `${f.first_quiz ? t('fr_step_quiz_done') : t('fr_step_quiz_wait')} · ${f.first_deposit ? t('fr_step_deposit_done') : t('fr_step_deposit_wait')}`;
  } else if (f.invited_by_me) {
    lines.push(f.invite_status === 'Referral.completed' ? t('fr_invited_earned') : f.invite_status === 'Referral.active' ? t('fr_invited_waiting') : t('fr_invited_none'));
  } else if (f.invited_me) {
    lines.push(t('fr_invited_you'));
  }
  if (f.status === 'active' && since && !f.invited_by_me && !f.invited_me) lines.push(t('fr_since', { date: since }));
  if (f.status === 'pending') lines.push(f.incoming ? t('fr_wants') : t('fr_sent'));
  if (f.status === 'none') lines.push(t('fr_played'));

  return (
    <div className={styles.row}>
      <Avatar name={f.names} image={f.image} />
      <div className={styles.who}>
        <p className={styles.name}>{f.names}</p>
        <p className={styles.handle}>{f.username}</p>
        {lines.length > 0 && <p className={(f.earned ?? 0) > 0 || (f.invite_status === 'Referral.completed' && f.invited_by_me && f.earned === undefined) ? `${styles.line} ${styles.lineGood}` : styles.line}>{lines.join(' · ')}</p>}
        {steps && <p className={styles.line}>{steps}</p>}
      </div>
      <div className={styles.rowActions}>
        {f.status === 'none' && <button type="button" className={styles.add} disabled={busy} onClick={onAdd}>{t('fr_add')}</button>}
        {f.status === 'pending' && f.incoming && (
          <>
            <button type="button" className={styles.add} disabled={busy} onClick={onAccept}>{t('fr_accept')}</button>
            <button type="button" className={styles.quiet} disabled={busy} onClick={onDecline}>{t('fr_decline')}</button>
          </>
        )}
        {f.status === 'pending' && !f.incoming && <button type="button" className={styles.quiet} disabled={busy} onClick={onCancel}>{t('fr_cancel')}</button>}
        {f.status === 'active' && <button type="button" className={styles.quiet} disabled={busy} onClick={onRemove}>{t('fr_remove')}</button>}
      </div>
    </div>
  );
}

function Avatar({ name, image }: { name: string; image: string | null }) {
  return <PersonAvatar src={image} name={name} size={44} alt="" />;
}
