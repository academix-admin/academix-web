'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useInfiniteScrollObserver, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useSearchController } from '@academix-admin/search-viewer';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { PaginateModel } from '@/models/paginate-model';
import { ChevronRightIcon } from '@/components/Icons/Icons';
import { SearchIcon } from '@/components/HeaderIcons/HeaderIcons';
import TopicPicture from '@/components/TopicPicture/TopicPicture';
import { useCategory } from './use-category';
import { recheck } from '@/lib/stacks/effects';
import MineOthers, { readAgain, type Lists, type Whose } from './mine-others';
import FindIn from './find-in';
import { MINE, nextAfter, once, pageSize, type Read } from './find-pages';
import styles from '../creator-flow.module.css';

/**
 * A category's topics (owner, 22 Dec 2026; one list at a time with pictures, 26 Dec 2026): each topic with its picture, how many
 * questions it has and how many are yours, and where it stands in review. A topic opens its questions; "Add a topic" floats.
 */

export type CreatorTopic = {
  topicsId: string;
  identity: string;
  image: string | null;
  approval: string;
  general: number;
  yours: number;
  sortCreatedId: string;
  sortUpdatedId: string;
};
type Sections = Lists<CreatorTopic>;

const KINDS = [...MINE, 'creator'];
const idOf = (x: CreatorTopic) => x.topicsId, nameOf = (x: CreatorTopic) => x.identity;
const bucket = (a: string) => {
  const n = (a || '').split('.').pop();
  return n === 'approved' ? 'approved' : n === 'rejected' ? 'rejected' : 'pending';
};

export function ApprovalChip({ approval }: { approval: string }) {
  const { t } = useLanguage();
  const b = bucket(approval);
  return <span className={`${styles.chip} ${styles[`chip_${b}`]}`}>{t(`approval_${b}`)}</span>;
}

export default function CreatorTopics({ categoryId }: { categoryId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('cf_topics_title'));
  const { shown: category } = useCategory(categoryId);
  const key = `creatorTopics:${categoryId}`;
  const [topics, demandTopics, setTopics] = useDemandState<Sections | null>(null, { key, scope: 'secondary_flow', deps: [lang] });
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [picked, setPicked] = useState<Whose | null>(null);

  // fetch_topics' types: your own are split by time (recent: changed in 7 days; favourite; private: the
  // rest), and `creator` is other people's. The app's topic library shows the same sections.
  const page = useCallback(async (type: string, after: string | null, words?: string): Promise<Read<CreatorTopic> | null> => {
    const { data, error } = await supabaseBrowser.rpc('fetch_topics', {
      p_locale: lang, p_limit_by: pageSize(type), p_after_topics: new PaginateModel({ sortId: after }).toJson(), p_type: type, p_category_id: categoryId, ...(words ? { p_search_key: words } : {}),
    });
    if (error) return null;
    const rows = ((data ?? []) as Record<string, unknown>[]).map((r) => ({
      topicsId: String(r.topics_id), identity: String(r.topics_identity ?? ''), image: (r.topics_image as string) || null,
      approval: String(r.approval ?? ''), general: Number(r.general_questions ?? 0), yours: Number(r.user_created_question ?? 0),
      sortCreatedId: String(r.sort_created_id ?? ''), sortUpdatedId: String(r.sort_updated_id ?? ''),
    }));
    return { rows, next: nextAfter(type, rows) };
  }, [lang, categoryId]);

  const load = useCallback(() => {
    setFailed(false);
    demandTopics(async ({ get, set }) => {
      const parts = await Promise.all(KINDS.map((k) => page(k, null)));
      if (parts.some((x) => !x)) { setFailed(true); return; }
      const others = parts.pop()!;
      set(readAgain({ yours: once(parts.flatMap((x) => x!.rows), idOf), others: others.rows, moreYours: !!parts.at(-1)?.next, moreOthers: !!others.next }, get(), idOf));
    });
  }, [demandTopics, page]);

  useEffect(() => { if (userData) load(); }, [userData, load]);

  usePageLifecycle(nav, { onResume: () => { if (userData) recheck(key); } }, [userData, key]);

  const open = (topic: CreatorTopic) => {
    search.close();   // opened from a search, it would stay over the page
    nav.provideObject('creatorTopic', () => topic, { global: true, scope: 'creator' });
    nav.push('creator_questions', { topicsId: topic.topicsId });
  };
  const which: Whose = picked ?? (topics && !topics.yours.length && topics.others.length ? 'others' : 'yours');
  const list = topics?.[which] ?? [], more = topics ? (which === 'yours' ? topics.moreYours : topics.moreOthers) : false;
  const loadMore = async () => {
    if (!topics || busy || !more || !list.length) return;
    setBusy(true);
    const mine = which === 'yours', last = list[list.length - 1];
    const next = await page(mine ? 'private' : 'creator', mine ? last.sortCreatedId : last.sortUpdatedId).catch(() => null);
    setBusy(false);
    if (next) setTopics({ ...topics, [which]: once([...list, ...next.rows], idOf), [mine ? 'moreYours' : 'moreOthers']: !!next.next });
  };
  const end = useInfiniteScrollObserver({ onLoadMore: loadMore, hasMore: more, loading: busy, rootMargin: '320px' });
  const [searchId, search, searching] = useSearchController();

  const rows = (items: CreatorTopic[]) => (
    <ul className={styles.list}>
      {items.map((tp) => (
        <li key={tp.topicsId}>
          <button type="button" className={styles.row} onClick={() => open(tp)}>
            <TopicPicture topic={tp.identity} image={tp.image} size={56} />
            <span className={styles.words}>
              <span className={styles.title}>{tp.identity}</span>
              <span className={styles.sub}>{t(tp.general === 1 ? 'cf_topic_counts_one' : 'cf_topic_counts', { n: String(tp.general), yours: String(tp.yours) })}</span>
            </span>
            <ApprovalChip approval={tp.approval} />
            <ChevronRightIcon className={styles.go} size={20} aria-hidden="true" />
          </button>
        </li>
      ))}
    </ul>
  );

  return (
    <>
    <Scaffold appBar={<Header title={t('cf_topics_title')} theme={theme} onBack={() => nav.pop()} position="static" actions={[{ icon: <SearchIcon />, onClick: search.open, ariaLabel: t('cf_topics_find') }]} />}>
      <div className={styles.page}>
        <div className={styles.lead}>
          <TopicPicture topic={category?.name ?? ''} image={category?.image} size={64} />
          <div className={styles.leadWords}>
            <h1 className={styles.leadTitle}>{category?.name ?? ' '}</h1>
            <p className={styles.leadSub}>{t('cf_topics_lead')}</p>
          </div>
        </div>
        <MineOthers value={which} onPick={setPicked} />

        {failed && !topics ? (
          <div className={styles.state}>
            <p>{t('cf_load_failed')}</p>
            <button type="button" className={styles.quiet} onClick={() => { StateStack.core.resetDemand('secondary_flow', key); load(); }}>{t('try_again')}</button>
          </div>
        ) : topics === null ? (
          <div className={styles.skeleton} aria-hidden="true" />
        ) : list.length === 0 ? (
          <div className={styles.none}><TopicPicture topic={category?.name ?? ''} size={120} /><h2>{t(which === 'yours' ? 'cf_topics_none' : 'cf_topics_empty')}</h2>{which === 'yours' && <p>{t('cf_topics_none_note')}</p>}</div>
        ) : (
          <>
            {rows(list)}
            {more && <div ref={end} className={styles.more} role="status">{busy ? t('loading') : ''}</div>}
          </>
        )}
        <FloatingActionSpacer />
        <FloatingAction label={t('nt_title_topic')} onClick={() => nav.push('creator_add_topic', { categoryId })} align="center" wide />
      </div>
    </Scaffold>
    <FindIn name="creator-topics" id={searchId} isOpen={searching} onClose={search.close} held={topics} words={nameOf} idOf={idOf} kinds={KINDS} read={page}
      label={t('cf_topics_find')} none={t('cf_topics_no_match')}>
      {(found) => <div className={styles.found}>{rows(found)}</div>}
    </FindIn>
    </>
  );
}
