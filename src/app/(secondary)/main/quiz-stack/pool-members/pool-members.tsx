'use client';

import { useCallback, useEffect, useRef } from 'react';
import Image from 'next/image';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { BackendPoolMemberModel, PoolMemberModel } from '@/models/pool-member';
import { PaginateModel } from '@/models/paginate-model';
import LoadingView from '@/components/LoadingView/LoadingView';
import ErrorView from '@/components/ErrorView/ErrorView';
import styles from './pool-members.module.css';

interface PoolMembersProps {
  poolsId: string;
}

type Loaded = { items: PoolMemberModel[]; more: boolean; error: boolean; loaded: boolean; count: number | null };
const PAGE = 30;

function initials(text: string): string {
  const w = text.trim().split(/\s+/).filter(Boolean);
  return ((w[0]?.[0] ?? '') + (w[1]?.[0] ?? '')).toUpperCase() || '?';
}

/**
 * Who is in a quiz (5.4c item 11, 22 Dec): everyone who has joined, in the order they joined, you
 * marked, with how many of the seats are taken. Kept live without polling: the pool's row carries
 * the seat count (_quiz_03), so a Realtime change re-reads the list, as does coming back to the page.
 * Kept in state-stack per pool (it lived in useState with a 10 s loop). The old page is in
 * _unused/academix-web/pool-members-v1.
 */
export default function PoolMembers({ poolsId }: PoolMembersProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_pool_members'));
  const { userData } = useUserData();
  const key = `pool-members:${poolsId}`;
  const [state, demand, set] = useDemandState<Loaded>({ items: [], more: false, error: false, loaded: false, count: null }, { key, scope: 'secondary_flow', deps: [key, lang] });
  const maxRef = useRef<number>(0);

  const readPage = useCallback(async (after: PaginateModel) => {
    const { data, error } = await supabaseBrowser.rpc('fetch_pool_members', {
      p_pool_id: poolsId, p_locale: lang, p_limit_by: PAGE, p_for_ranking: false, p_after_pool_members: after.toJson(),
    });
    if (error) return null;
    return ((data ?? []) as BackendPoolMemberModel[]).map((r) => new PoolMemberModel(r));
  }, [poolsId, lang]);

  const readSeats = useCallback(async () => {
    const { data } = await supabaseBrowser.from('pools_table').select('pools_members_count, challenge_id').eq('pools_id', poolsId).maybeSingle();
    if (data?.challenge_id && !maxRef.current) {
      const { data: c } = await supabaseBrowser.from('challenge_table').select('challenge_max_participants').eq('challenge_id', data.challenge_id).maybeSingle();
      maxRef.current = c?.challenge_max_participants ?? 0;
    }
    return data?.pools_members_count ?? null;
  }, [poolsId]);

  const load = useCallback(() => {
    if (!userData) return;
    demand(async ({ get, set: put }) => {
      const [items, count] = await Promise.all([readPage(new PaginateModel()), readSeats()]);
      if (!items) { put({ ...get(), error: true, loaded: true }); return; }
      put({ items, more: items.length >= PAGE, error: false, loaded: true, count }, { override: true });
    });
  }, [userData, demand, readPage, readSeats]);

  useEffect(() => { load(); }, [load]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', key); load(); }, [key, load]);
  usePageLifecycle(nav, { onResume: () => reload() }, [reload]);

  // Live: the seat count on the pool's row changes on every join and leave.
  useEffect(() => {
    const channel = supabaseBrowser
      .channel(`pool-members:${poolsId}`)
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'pools_table', filter: `pools_id=eq.${poolsId}` }, (payload) => {
        const count = (payload.new as { pools_members_count?: number }).pools_members_count;
        if (typeof count === 'number' && count !== state.count) reload();
      })
      .subscribe();
    return () => { void supabaseBrowser.removeChannel(channel); };
  }, [poolsId, state.count, reload]);

  const loadMore = async () => {
    if (!state.more || state.items.length === 0) return;
    const last = state.items[state.items.length - 1];
    const next = await readPage(new PaginateModel({ sortId: last.sortCreatedId }));
    if (!next) return;
    set((prev) => {
      const seen = new Set(prev.items.map((m) => m.userDetails.userId));
      return { ...prev, items: [...prev.items, ...next.filter((m) => !seen.has(m.userDetails.userId))], more: next.length >= PAGE };
    });
  };
  const sentinel = useRef<HTMLDivElement | null>(null);
  const loadMoreRef = useRef(loadMore);
  loadMoreRef.current = loadMore;
  useEffect(() => {
    const el = sentinel.current;
    if (!el) return;
    const io = new IntersectionObserver((entries) => { if (entries.some((e) => e.isIntersecting)) void loadMoreRef.current(); });
    io.observe(el);
    return () => io.disconnect();
  });

  const count = state.count ?? state.items.length;
  return (
    <Scaffold appBar={<Header title={t('pm_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {!state.loaded ? (
          <LoadingView />
        ) : state.error && state.items.length === 0 ? (
          <ErrorView text={t('qc_load_failed')} buttonText={t('try_again')} onButtonClick={reload} />
        ) : (
          <>
            <p className={styles.count} aria-live="polite">
              {maxRef.current > 0 ? t('qz_joined', { n: String(count), max: String(maxRef.current) }) : t('pm_count', { n: String(count) })}
            </p>
            {state.items.length === 0 ? (
              <p className={styles.empty}>{t('pm_empty')}</p>
            ) : (
              <ul className={styles.list}>
                {state.items.map((m) => (
                  <li key={m.poolsMemberId || m.userDetails.userId} className={m.poolsMembersIsUser ? `${styles.row} ${styles.rowMe}` : styles.row}>
                    {m.userDetails.userImage ? (
                      <Image className={styles.avatar} src={m.userDetails.userImage} alt="" width={40} height={40} />
                    ) : (
                      <span className={styles.avatar} aria-hidden="true">{initials(m.userDetails.userName || m.userDetails.userUsername)}</span>
                    )}
                    <span className={styles.who}>
                      <span className={styles.name}>{m.userDetails.userUsername || m.userDetails.userName}</span>
                      {m.userDetails.userName && m.userDetails.userUsername && <span className={styles.sub}>{m.userDetails.userName}</span>}
                    </span>
                    {m.poolsMembersIsUser && <span className={styles.you}>{t('qr_you')}</span>}
                  </li>
                ))}
              </ul>
            )}
            {state.more && <div ref={sentinel} className={styles.sentinel} />}
          </>
        )}
      </div>
    </Scaffold>
  );
}
