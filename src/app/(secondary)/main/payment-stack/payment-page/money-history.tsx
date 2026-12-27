import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useInfiniteScrollObserver, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { SearchViewer, useSearchController, type SearchResult } from '@academix-admin/search-viewer';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useUserBalance } from '@/lib/stacks/user-balance-stack';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { transactionSubscriptionManager, type TransactionChangeEvent } from '@/lib/managers/TransactionSubscriptionManager';
import { poolsSubscriptionManager, type PoolChangeEvent } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { supabaseBrowser } from '@/lib/supabase/client';
import { PaginateModel } from '@/models/paginate-model';
import { TransactionModel, type BackendTransactionModel } from '@/models/transaction-model';
import { Skeleton, SkeletonList } from '@/components/Skeleton/Skeleton';
import PageLoading from '@/components/Skeleton/PageLoading';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import FeedScene from '@/components/FeedScene/FeedScene';
import { SearchIcon } from '@/components/HeaderIcons/HeaderIcons';
import TransactionRow from '../payment-ui/transaction-row';
import { byDay, putOver, txFacts } from '../payment-ui/tx-words';
import styles from './payment-page.module.css';

const FIRST = 15, MORE = 20, waits = (x: TransactionModel) => [x.transactionSenderStatus, x.transactionReceiverStatus].includes('TransactionStatus.pending');

/** Everything that came in and went out, by day. Held rows show at once; the newest are read again when the page is back in front, and when
 *  the balance changes (a prize landing), so nothing here is ever refreshed by hand. */
export default function MoneyHistory() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const [list, demand, setList, { isHydrated }] = useTransactionModel(lang);
  const [balance] = useUserBalance(lang);
  const [read, setRead] = useState(false), [failed, setFailed] = useState(false), [more, setMore] = useState<'no' | 'yes' | 'failed'>('no'), [ended, setEnded] = useState(false);
  const me = userData?.usersId;

  const ask = useCallback(async (most: number, after?: string, search?: string): Promise<TransactionModel[] | null> => {
    const { data, error } = await supabaseBrowser.rpc('fetch_user_transactions', { p_locale: lang, p_limit_by: most, p_after_transactions: new PaginateModel(after ? { sortId: after } : undefined).toJson(), ...(search ? { p_search_key: search } : {}) });
    if (error) { console.error('[MoneyHistory]', error); return null; }
    return ((data ?? []) as BackendTransactionModel[]).map((row) => new TransactionModel(row));
  }, [lang]);

  const newest = useCallback(async () => {
    if (!me) return;
    const rows = await ask(FIRST).catch(() => null);
    setFailed(!rows); setRead(true);
    if (rows) setList((was) => putOver(was, rows));
  }, [me, ask, setList]);
  useEffect(() => { if (me) demand(async () => { await newest(); }); }, [me, demand, newest]);
  usePageLifecycle(nav, { onResume: () => void newest() }, [newest]);
  const had = useRef<number | null>(null);
  useEffect(() => {
    const now = balance ? Number(balance.usersBalanceAmount) : null, was = had.current;
    had.current = now;
    if (was !== null && now !== null && was !== now) void newest();
  }, [balance, newest]);

  // The page a row opens, and the ones above it, read the record from here.
  useEffect(() => (isHydrated ? nav.provideObject('getTransactionById', () => (id: string) => list.find((x) => x.transactionId === id), { global: true, scope: 'payment-transactions' }) : undefined), [isHydrated, list, nav]);

  // One still on its way is watched until it settles; a deleted quiz takes its rows with it.
  useEffect(() => {
    const changed = ({ eventType, newRecord: x, oldRecordId }: TransactionChangeEvent) => {
      if (eventType === 'DELETE' && oldRecordId) return setList((was) => was.filter((m) => m.transactionId !== oldRecordId));
      if (!x) return;
      if (!waits(x)) transactionSubscriptionManager.removeTransactionId(x.transactionId);
      setList((was) => was.map((m) => (m.transactionId === x.transactionId ? TransactionModel.from(m).copyWith({ transactionReceiverStatus: x.transactionReceiverStatus, transactionSenderStatus: x.transactionSenderStatus }) : m)));
    };
    const pool = ({ eventType, oldRecordId }: PoolChangeEvent) => { if (eventType === 'DELETE' && oldRecordId) setList((was) => was.filter((m) => m.poolsId !== oldRecordId)); };
    transactionSubscriptionManager.attachListener(changed); poolsSubscriptionManager.attachListener(pool);
    return () => { transactionSubscriptionManager.removeListener(changed); poolsSubscriptionManager.removeListener(pool); };
  }, [setList]);
  useEffect(() => {
    const added = list.filter(waits).map((x) => transactionSubscriptionManager.addTransactionId(x.transactionId, { override: false, update: false }));
    if (added.some(Boolean)) transactionSubscriptionManager.updateSubscription();
  }, [list]);

  const next = async () => {
    const last = list.at(-1);
    if (!me || !last || more === 'yes' || ended) return;
    setMore('yes');
    const rows = await ask(MORE, last.sortCreatedId).catch(() => null);
    setMore(rows ? 'no' : 'failed');
    if (!rows) return;
    if (rows.length < MORE) setEnded(true);
    setList((was) => putOver(was, rows));
  };
  const loader = useInfiniteScrollObserver({ onLoadMore: () => { if (more !== 'failed') void next(); } });

  const [searchId, search, searching] = useSearchController();
  const [found, setFound] = useState<SearchResult<TransactionModel>[]>([]);
  const open = (x: TransactionModel) => { search.close(); void nav.push('view_transaction', { transactionId: x.transactionId }); };
  const inWords = (x: TransactionModel) => { const f = txFacts(x); return `${t(f.name)} ${f.via ?? ''} ${f.amount} ${x.transactionSenderReference ?? ''}`.toLowerCase(); };
  const days = useMemo(() => byDay(list, lang), [list, lang]);

  return (
    <section className={styles.history} aria-label={t('transactions_text')}>
      <div className={styles.historyTop}><h2>{t('transactions_text')}</h2>{list.length > 0 && <button type="button" className={styles.find} aria-label={t('search_text')} onClick={search.open}><SearchIcon /></button>}</div>
      {list.length ? <>
        {days.map((d) => <div key={d.list[0].transactionId} className={styles.day}><h3>{d.name}</h3>{d.list.map((x) => <TransactionRow key={x.transactionId} transaction={x} onClick={() => open(x)} />)}</div>)}
        {!ended && <div ref={loader} className={styles.more}>{more === 'yes' && <i className={styles.spinner} role="status" aria-label={t('loading')} />}</div>}
        {more === 'failed' && <p className={styles.said} role="alert">{t('pm_more_failed')}<button type="button" onClick={() => void next()}>{t('try_again')}</button></p>}
      </> : failed ? <p className={styles.said} role="alert">{t('pm_history_failed')}<button type="button" onClick={() => void newest()}>{t('try_again')}</button></p>
        : !read ? <Skeleton label={t('loading')}><SkeletonList rows={5} /></Skeleton>
        : <div className={styles.none}><span aria-hidden="true"><FeedScene scene="world" live still /></span><h3>{t('pm_none')}</h3><p>{t('pm_none_note')}</p></div>}

      <SearchViewer<TransactionModel, PaginateModel>
        historyRoute="search:transactions" id={searchId} isOpen={searching} onClose={search.close} debounceMs={350} minQueryLength={1}
        onInitialData={(text) => (text ? list.filter((x) => inWords(x).includes(text.toLowerCase())) : list)} localDataDeps={[list]}
        queryData={async (cursor, text) => {
          const rows = (await ask(MORE, cursor?.sortId ? String(cursor.sortId) : undefined, text).catch(() => null)) ?? [], last = rows.at(-1);
          return { data: rows, cursor: last ? new PaginateModel({ sortId: last.sortCreatedId }) : undefined };
        }}
        onRemoveDuplicateBy={(x) => x.transactionId} onResult={setFound}
        searchProp={{ text: t('search_text'), textColor: 'var(--ink)', autoFocus: true, background: theme === 'light' ? '#f5f5f5' : '#272727', padding: { l: '4px', r: '4px', t: '0px', b: '0px' } }}
        loadingProp={{ view: <PageLoading /> }} noResultProp={{ view: <NoResultsView text={t('no_result_text')} /> }} errorProp={{ view: <ErrorView text={t('error_occurred')} /> }}
        layoutProp={{ gapBetweenSearchAndContent: '12px', searchBackground: 'var(--bg)', maxWidth: '800px' }} childrenDirection="vertical"
      >
        {found.map((r) => <div key={r.data.transactionId} className={styles.found}><TransactionRow transaction={r.data} dated onClick={() => open(r.data)} /></div>)}
      </SearchViewer>
    </section>
  );
}
