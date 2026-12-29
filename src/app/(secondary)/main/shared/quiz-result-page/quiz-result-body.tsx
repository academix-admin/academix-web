'use client';

import { Avatar as PersonAvatar } from '@academix-admin/avatar';
import { useCallback, useEffect, useRef, type ReactNode } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from '@/lib/stacks/user-stack';
import { BackendPoolMemberModel, PoolMemberModel } from '@/models/pool-member';
import { PaginateModel } from '@/models/paginate-model';
import PageLoading from '@/components/Skeleton/PageLoading';
import ErrorView from '@/components/ErrorView/ErrorView';
import actions from '@/styles/actions.module.css';
import styles from './quiz-result-page.module.css';
import { useToast } from '@academix-admin/toast';
import { shareLink } from '@/app/(public)/practise/share';
import { QuizReview } from './quiz-review';
import SponsoredCard from '@/components/SponsoredCard/SponsoredCard';

/**
 * A finished quiz (ACADEMIX_PLAN 5.4b, 22 Dec; opened from Home's history and a transaction), as the
 * app's result screen: your place and what you won first, then your points, right answers and time,
 * then everyone who played in rank order. The old podium with a Rank/Reward switch is in
 * _unused/academix-web/quiz-result-v1. Read with get_quiz_result (the server knows who you are) and
 * paged with fetch_pool_members; kept in state-stack per pool.
 */
type Result = { me: PoolMemberModel; members: PoolMemberModel[]; more: boolean; topicId?: string | null };
/** _quiz_04: your prize, when it is being checked or was voided after a review. */
type Hold = { status: string; amount: number; releaseAt: string | null };
type Loaded = { data: (Result & { hold?: Hold | null }) | null; error: boolean };
const PAGE = 20;

/** Time spent answering, plainly: "850ms", "1.4s", "22s", "2m 5s" (as Home's history). */
function spent(seconds: number): string {
  if (seconds < 1) return `${Math.round(seconds * 1000)}ms`;
  if (seconds < 60) return `${Number(seconds.toFixed(1))}s`;
  return `${Math.floor(seconds / 60)}m ${Math.round(seconds % 60)}s`;
}

/**
 * The result itself (5.4c item 10): used by the result page (history, a transaction) and by the end of
 * a quiz, so both read the same. `actions` sits under the summary (Play again on the quiz page).
 */
export function QuizResultBody({ poolsId, actions: slot }: { poolsId: string; actions?: ReactNode }) {
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const toast = useToast();
  const key = `quiz-result:${poolsId}`;
  const [state, demand, set] = useDemandState<Loaded>({ data: null, error: false }, { key, scope: 'secondary_flow', deps: [key, lang] });

  const load = useCallback(() => {
    if (!userData || !poolsId) return;
    demand(async ({ get, set: put }) => {
      const [{ data, error }, holdRes] = await Promise.all([
        supabaseBrowser.rpc('get_quiz_result', { p_pool_id: poolsId, p_locale: lang }),
        supabaseBrowser.rpc('integrity_my_hold', { p_locale: lang, p_pool_id: poolsId }),
      ]);
      const h = holdRes.data;
      const hold: Hold | null = h && h.status && h.status !== 'Hold.none'
        ? { status: h.status, amount: Number(h.amount ?? 0), releaseAt: h.release_at ?? null } : null;
      if (error || !data || data.status !== 'Pool.success' || !data.quiz) {
        put({ data: get().data, error: true });
        return;
      }
      const members = ((data.members ?? []) as BackendPoolMemberModel[]).map((r) => new PoolMemberModel(r))
        .sort((a, b) => a.poolsMembersRank - b.poolsMembersRank);
      put({ data: { me: new PoolMemberModel(data.quiz), members, more: members.length >= PAGE, hold, topicId: (data.topics_id as string | undefined) ?? null }, error: false });
    });
  }, [userData, poolsId, lang, demand]);

  useEffect(() => { load(); }, [load]);
  const retry = () => { StateStack.core.resetDemand('secondary_flow', key); load(); };

  const loadMore = async () => {
    const cur = state.data;
    if (!cur?.more || cur.members.length === 0) return;
    const last = cur.members[cur.members.length - 1];
    const { data, error } = await supabaseBrowser.rpc('fetch_pool_members', {
      p_pool_id: poolsId, p_locale: lang, p_limit_by: PAGE, p_for_ranking: true,
      p_after_pool_members: new PaginateModel({ sortId: String(last.poolsMembersRank) }).toJson(),
    });
    if (error) return;
    const next = ((data ?? []) as BackendPoolMemberModel[]).map((r) => new PoolMemberModel(r));
    set((prev) => {
      if (!prev.data) return prev;
      const seen = new Set(prev.data.members.map((m) => m.userDetails.userId));
      const members = [...prev.data.members, ...next.filter((m) => !seen.has(m.userDetails.userId))]
        .sort((a, b) => a.poolsMembersRank - b.poolsMembersRank);
      return { ...prev, data: { ...prev.data, members, more: next.length >= PAGE } };
    });
  };
  // Its own sentinel: the body also renders outside the navigation stack (the quiz page).
  const loaderRef = useRef<HTMLDivElement | null>(null);
  const loadMoreRef = useRef(loadMore);
  loadMoreRef.current = loadMore;
  useEffect(() => {
    const el = loaderRef.current;
    if (!el) return;
    const io = new IntersectionObserver((entries) => { if (entries.some((e) => e.isIntersecting)) void loadMoreRef.current(); });
    io.observe(el);
    return () => io.disconnect();
  });

  const place = (rank: number) =>
    rank === 1 ? t('rank_1st', { rank }) : rank === 2 ? t('rank_2nd', { rank }) : rank === 3 ? t('rank_3rd', { rank }) : t('rank_other', { rank });

  const r = state.data;
  if (!r && !state.error) return <PageLoading card onRetry={retry} />;
  if (!r) return <ErrorView text={t('error_occurred')} buttonText={t('try_again')} onButtonClick={retry} />;
  return (
        <div className={styles.page}>
          <section className={styles.summary} aria-labelledby="qr-place">
            <p className={styles.label}>{t('qr_your_place')}</p>
            <p id="qr-place" className={styles.place}>
              {place(r.me.poolsMembersRank)}
              {!r.more && r.members.length > 1 && <span className={styles.of}> {t('qr_of', { n: String(r.members.length) })}</span>}
            </p>
            {/* _quiz_04 (APM): a prize being checked, or not paid after a review, says so plainly. */}
            {r.hold?.status === 'Hold.held' ? (
              <p className={styles.checking} role="status">
                {t('qr_prize_checking', { coins: Math.round(r.hold.amount).toLocaleString(lang),
                  date: r.hold.releaseAt ? new Date(r.hold.releaseAt).toLocaleString(lang, { weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }) : '' })}
              </p>
            ) : r.hold?.status === 'Hold.voided' ? (
              <p className={styles.won}>{t('qr_prize_voided', { coins: Math.round(r.hold.amount).toLocaleString(lang) })}</p>
            ) : (
              <p className={r.me.poolsMembersPaidAmount > 0 ? `${styles.won} ${styles.wonYes}` : styles.won}>
                {r.me.poolsMembersPaidAmount > 0
                  ? t('hist_coins_won', { coins: Math.round(r.me.poolsMembersPaidAmount).toLocaleString(lang) })
                  : t('qr_no_coins')}
              </p>
            )}
            <dl className={styles.figures}>
              <div><dt>{t('qr_points')}</dt><dd>{Math.round(r.me.poolsMembersPoints).toLocaleString(lang)}</dd></div>
              <div><dt>{t('qr_right')}</dt><dd>{t('qr_right_value', { done: String(r.me.poolsCompletedQuestionTrackerSize), total: String(r.me.challengeQuestionCount) })}</dd></div>
              <div><dt>{t('qr_time')}</dt><dd>{r.me.poolsCompletedQuestionTrackerTime > 0 ? spent(r.me.poolsCompletedQuestionTrackerTime) : '–'}</dd></div>
            </dl>
          </section>
          {slot}
          {/* Owner, 23 Dec: growth through sharing. Your result, with a link that brings friends in as yours. */}
          <button type="button" className={styles.challenge} onClick={async () => {
            // The same topic, free and with no account: the friend plays before anything is asked of them.
            const right = r.me.poolsCompletedQuestionTrackerSize, total = r.me.challengeQuestionCount;
            const text = t('qr_challenge_text', { place: place(r.me.poolsMembersRank), right: String(right), total: String(total) });
            const sent = await shareLink(r.topicId ? `/practise/${r.topicId}` : '/practise', text, userData?.usersUsername, r.topicId && right > 0 ? { n: right, total } : null);
            if (sent === 'copied') toast.show({ id: 'qr-copied', tone: 'success', message: t('share_copied') });
          }}>{t('qr_challenge')}</button>

          <section aria-labelledby="qr-everyone" className={styles.everyone}>
            <h2 id="qr-everyone" className={styles.h2}>{t('qr_everyone')}</h2>
            {r.members.length === 0 ? (
              <p className={styles.note}>{t('qr_no_members')}</p>
            ) : (
              <ol className={styles.list}>
                {r.members.map((m) => (
                  <li key={m.poolsMemberId || m.userDetails.userId} className={m.poolsMembersIsUser ? `${styles.row} ${styles.rowMe}` : styles.row}>
                    <span className={styles.rank}>{m.poolsMembersRank}</span>
                    <PersonAvatar src={m.userDetails.userImage} name={m.userDetails.userName || m.userDetails.userUsername} size={36} alt="" ring={m.poolsMembersIsUser} />
                    <span className={styles.who}>
                      <span className={styles.name}>{m.poolsMembersIsUser ? t('qr_you') : m.userDetails.userUsername || m.userDetails.userName}</span>
                      <span className={styles.line}>
                        {t('hist_points', { points: Math.round(m.poolsMembersPoints).toLocaleString(lang) })} · {t('hist_answered', { done: String(m.poolsCompletedQuestionTrackerSize), total: String(m.challengeQuestionCount) })}
                        {m.poolsCompletedQuestionTrackerTime > 0 ? ` · ${spent(m.poolsCompletedQuestionTrackerTime)}` : ''}
                      </span>
                    </span>
                    <span className={m.poolsMembersPaidAmount > 0 ? styles.prize : styles.noPrize}>
                      {m.poolsMembersPaidAmount > 0 ? `+${Math.round(m.poolsMembersPaidAmount).toLocaleString(lang)}` : '–'}
                    </span>
                  </li>
                ))}
              </ol>
            )}
            {r.more && <div ref={loaderRef} className={styles.sentinel} />}
            {state.error && <button type="button" className={actions.link} onClick={retry}>{t('try_again')}</button>}
          </section>
          <QuizReview poolsId={poolsId} />
          {/* 5.4n: between rounds = after a game, never during play */}
          <SponsoredCard placement="between_rounds" />
        </div>
  );
}
