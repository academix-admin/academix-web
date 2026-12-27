'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { useNav, usePageLifecycle, Scaffold, useInfiniteScrollObserver } from '@academix-admin/navigation-stack';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useSearchController } from '@academix-admin/search-viewer';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { SearchIcon } from '@/components/HeaderIcons/HeaderIcons';
import FeedScene from '@/components/FeedScene/FeedScene';
import { ownPicture, topicScene } from '@/lib/feed/topic-scene';
import { PaginateModel } from '@/models/paginate-model';
import { UserQuizCreatorCategoryModel as Category, type BackendCreatorCategoryRow } from '@/models/user-quiz-creator-category-model';
import { recheck } from '@/lib/stacks/effects';
import MineOthers, { readAgain, type Lists, type Whose } from '../creator-topics/mine-others';
import FindIn from '../creator-topics/find-in';
import { MINE, nextAfter, once, pageSize, type Read } from '../creator-topics/find-pages';
import flow from '../creator-flow.module.css';
import styles from './creator-library.module.css';

/**
 * The library (owner, 26 Dec 2026): every category as a big picture, yours or other creators', one list at a time. A category opens
 * its topics; "Add a category" floats. A reviewer sees the one list waiting for them. Identity and what may be seen are the server's
 * (`fetch_categories`); the category goes along as an object, its id in the push.
 */

type Sections = Lists<Category>;
const idOf = (c: Category) => c.topicCategoryId, nameOf = (c: Category) => c.topicCategoryIdentity;

export default function CreatorLibrary({ pType = 'creator', reviewerTab = null }: { pType?: string; reviewerTab?: string | null }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const reviewing = pType === 'reviewer', title = t(reviewing ? 'review_queue_text' : 'creator_library_text');
  nav.title(title);

  const key = reviewing ? `creatorCategories:review:${reviewerTab ?? ''}` : 'creatorCategories';
  const [held, demand, setHeld] = useDemandState<Sections | null>(null, { key, persist: true, scope: 'secondary_flow', deps: [lang] });
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [picked, setPicked] = useState<Whose | null>(null);

  const read = useCallback(async (type: string, after: string | null, find?: string): Promise<Read<Category> | null> => {
    const { data, error } = await supabaseBrowser.rpc('fetch_categories', {
      p_locale: lang, p_type: type, p_limit_by: pageSize(type), p_after_categories: new PaginateModel({ sortId: after }).toJson(),
      ...(find ? { p_search_key: find } : {}), ...(type === 'reviewer' ? { p_reviewer_tab: reviewerTab } : {}),
    });
    if (error) return null;
    const rows = ((data ?? []) as BackendCreatorCategoryRow[]).map((r) => new Category(r));
    return { rows, next: nextAfter(type, rows) };
  }, [lang, reviewerTab]);

  const kinds = useMemo(() => (reviewing ? ['reviewer'] : [...MINE, 'creator']), [reviewing]);
  const load = useCallback(() => {
    setFailed(false);
    demand(async ({ get, set }) => {
      const parts = await Promise.all(kinds.map((k) => read(k, null)));
      if (parts.some((x) => !x)) { setFailed(true); return; }
      const others = parts.pop()!;
      set(readAgain({ yours: once(parts.flatMap((x) => x!.rows), idOf), others: others.rows, moreYours: !!parts.at(-1)?.next, moreOthers: !!others.next }, get(), idOf));
    });
  }, [demand, read, kinds]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) recheck(key); } }, [userData, key]);

  const which: Whose = reviewing ? 'others' : picked ?? (held && !held.yours.length && held.others.length ? 'others' : 'yours');
  const list = held?.[which] ?? [], more = !!held && (which === 'yours' ? held.moreYours : held.moreOthers);
  const loadMore = useCallback(async () => {
    if (!held || busy || !more || !list.length) return;
    setBusy(true);
    const last = list[list.length - 1], mine = which === 'yours';
    const next = await read(mine ? 'private' : reviewing ? 'reviewer' : 'creator', mine ? last.sortCreatedId : last.sortUpdatedId).catch(() => null);
    setBusy(false);
    if (next) setHeld({ ...held, [which]: once([...list, ...next.rows], idOf), [mine ? 'moreYours' : 'moreOthers']: !!next.next });
  }, [held, busy, more, list, which, read, reviewing, setHeld]);
  const end = useInfiniteScrollObserver({ onLoadMore: loadMore, hasMore: more, loading: busy, rootMargin: '320px' });

  const [searchId, search, searching] = useSearchController();
  // From a search too: it closes, or it would stay over the page it opened.
  const open = useCallback((c: Category) => {
    search.close();
    nav.provideObject('creatorCategory', () => c, { global: true, scope: 'creator' });
    nav.push('creator_topics', { categoryId: c.topicCategoryId });
  }, [nav, search]);

  const me = userData?.usersId;
  const grid = (items: Category[]) => (
    <ul className={styles.grid}>{items.map((c) => <li key={c.topicCategoryId}><Tile category={c} mine={c.creatorId === me} onOpen={() => open(c)} /></li>)}</ul>
  );

  return (
    <>
      <Scaffold appBar={<Header title={title} theme={theme} onBack={() => nav.pop()} position="static" actions={[{ icon: <SearchIcon />, onClick: search.open, ariaLabel: t('cl_find') }]} />}>
        <div className={styles.page}>
          {!reviewing && <div className={styles.switch}><MineOthers value={which} onPick={setPicked} /></div>}
          {failed && !held ? (
            <div className={flow.state}>
              <p>{t('cf_load_failed')}</p>
              <button type="button" className={flow.quiet} onClick={() => { StateStack.core.resetDemand('secondary_flow', key); load(); }}>{t('try_again')}</button>
            </div>
          ) : !held ? (
            <div className={styles.grid} aria-hidden="true">{[0, 1, 2, 3].map((i) => <div key={i} className={styles.wait} />)}</div>
          ) : !list.length ? (
            <div className={flow.none}>
              <div className={styles.nonePicture} aria-hidden="true"><FeedScene scene={topicScene('')} still /></div>
              <h2>{t(reviewing ? 'cl_queue_empty' : which === 'yours' ? 'cl_none' : 'cl_empty')}</h2>
              {!reviewing && which === 'yours' && <p>{t('cl_none_note')}</p>}
            </div>
          ) : (
            <>
              {grid(list)}
              {more && <div ref={end} className={styles.more} />}
              {busy && <div className={styles.grid} aria-hidden="true"><div className={styles.wait} /><div className={styles.wait} /></div>}
            </>
          )}
          {!reviewing && <><FloatingActionSpacer /><FloatingAction label={t('nt_title_category')} onClick={() => nav.push('creator_add_category')} align="center" wide /></>}
        </div>
      </Scaffold>

      <FindIn<Category> name="creator-library" id={searchId} isOpen={searching} onClose={search.close} held={held} words={nameOf} idOf={idOf} kinds={kinds} read={read}
        label={t('cl_find')} none={t('cl_no_match')}>
        {(found) => <div className={styles.found}>{grid(found)}</div>}
      </FindIn>
    </>
  );
}

/** A category's own picture, or the drawing that suits its name, with what is in it. */
function Tile({ category: c, mine, onOpen }: { category: Category; mine: boolean; onOpen: () => void }) {
  const { t } = useLanguage();
  const [broken, setBroken] = useState(false);
  const picture = ownPicture(c.topicCategoryImageUrl);
  const count = (n: number, one: string, many: string) => t(n === 1 ? one : many, { n: String(n) });
  return (
    <button type="button" className={styles.tile} onClick={onOpen}>
      <span className={styles.picture} aria-hidden="true">
        {/* eslint-disable-next-line @next/next/no-img-element -- its writer's own stored picture */}
        {picture && !broken ? <img src={picture} alt="" loading="lazy" onError={() => setBroken(true)} /> : <FeedScene scene={topicScene(c.topicCategoryIdentity)} still />}
      </span>
      {c.approvalBucket !== 'approved' && <span className={`${styles.chip} ${c.approvalBucket === 'rejected' ? styles.chip_rejected : ''}`}>{t(`approval_${c.approvalBucket}`)}</span>}
      <span className={styles.words}>
        <b>{c.topicCategoryIdentity}</b>
        <span>{mine || c.topicsCount || c.questionsCount || !c.usernameText ? `${count(c.topicsCount, 'cl_topic', 'cl_topics')} · ${count(c.questionsCount, 'cl_question', 'cl_questions')}` : c.usernameText}</span>
      </span>
    </button>
  );
}
