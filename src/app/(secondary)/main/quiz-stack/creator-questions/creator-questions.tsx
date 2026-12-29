'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useInfiniteScrollObserver, useNav, useObject, usePageLifecycle } from '@academix-admin/navigation-stack';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { Header } from '@academix-admin/header';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useSearchController } from '@academix-admin/search-viewer';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { PaginateModel } from '@/models/paginate-model';
import { SearchIcon } from '@/components/HeaderIcons/HeaderIcons';
import TopicPicture from '@/components/TopicPicture/TopicPicture';
import { ApprovalChip, type CreatorTopic } from '../creator-topics/creator-topics';
import { recheck } from '@/lib/stacks/effects';
import MineOthers, { readAgain, type Lists, type Whose } from '../creator-topics/mine-others';
import FindIn from '../creator-topics/find-in';
import { nextAfter, once, pageSize, type Read } from '../creator-topics/find-pages';
import { sentence } from '../creator-add-question/question-rules';
import styles from '../creator-flow.module.css';

/**
 * A topic's questions (owner, 22 Dec 2026: web reaches the app's creator flow), as the app's question
 * library: each question with its type, its time, a picture when it has one, and where it stands in
 * review. The topic arrives as an id (and an object from the topics page), read from the database
 * otherwise.
 */

type CreatorQuestion = {
  id: string;
  text: string;
  image: string | null;
  approval: string;
  type: string;
  seconds: number;
  sortCreatedId: string;
  sortUpdatedId: string;
};
type Sections = Lists<CreatorQuestion>;

const KINDS = ['private', 'creator'];
const idOf = (x: CreatorQuestion) => x.id, nameOf = (x: CreatorQuestion) => x.text;

export default function CreatorQuestions({ topicsId }: { topicsId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('cf_questions_title'));
  const providedObj = useObject<CreatorTopic>('creatorTopic', { global: true, scope: 'creator' });
  const provided = providedObj.isProvided ? providedObj.getter() : null;
  const [read, setRead] = useState<{ name: string; image: string | null } | null>(null);
  const topic = read ?? (provided?.topicsId === topicsId ? { name: provided.identity, image: provided.image } : null);
  const known = topic !== null;
  const key = `creatorQuestions:${topicsId}`;
  const [questions, demandQuestions, setQuestions] = useDemandState<Sections | null>(null, { key, scope: 'secondary_flow', deps: [lang] });
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [picked, setPicked] = useState<Whose | null>(null);

  // fetch_questions' types: `private` is yours, `creator` other people's (as the app's question library).
  const page = useCallback(async (type: string, after: string | null, words?: string): Promise<Read<CreatorQuestion> | null> => {
    const { data, error } = await supabaseBrowser.rpc('fetch_questions', {
      p_locale: lang, p_limit_by: pageSize(type), p_after_questions: new PaginateModel({ sortId: after }).toJson(), p_type: type, p_topic_id: topicsId, ...(words ? { p_search_key: words } : {}),
    });
    if (error) return null;
    const rows = ((data ?? []) as Record<string, any>[]).map((r) => ({
      id: String(r.questions_id), text: String(r.questions_text ?? ''), image: r.questions_image || null, approval: String(r.approval ?? ''),
      type: String(r.type_data?.question_type_identity ?? ''),
      seconds: Number(r.time_data?.question_time_value ?? 0),
      sortCreatedId: String(r.sort_created_id ?? ''), sortUpdatedId: String(r.sort_updated_id ?? ''),
    }));
    return { rows, next: nextAfter(type, rows) };
  }, [lang, topicsId]);

  const load = useCallback(() => {
    setFailed(false);
    demandQuestions(async ({ get, set }) => {
      const [yours, others] = await Promise.all([page('private', null), page('creator', null)]);
      if (!yours || !others) { setFailed(true); return; }
      set(readAgain({ yours: yours.rows, others: others.rows, moreYours: !!yours.next, moreOthers: !!others.next }, get(), idOf));
    });
  }, [demandQuestions, page]);

  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) recheck(key); } }, [userData, key]);

  useEffect(() => {
    if (known || !userData) return;
    void (async () => {
      const { data } = await supabaseBrowser.rpc('get_topic_by_id', { p_locale: lang, p_topic_id: topicsId });
      if (data) setRead({ name: data.topics_identity ?? '', image: data.topics_image ?? null });
    })();
  }, [known, userData, lang, topicsId]);

  const which: Whose = picked ?? (questions && !questions.yours.length && questions.others.length ? 'others' : 'yours');
  const list = questions?.[which] ?? [], more = questions ? (which === 'yours' ? questions.moreYours : questions.moreOthers) : false;
  const loadMore = async () => {
    if (!questions || busy || !more || !list.length) return;
    setBusy(true);
    const mine = which === 'yours', last = list[list.length - 1];
    const next = await page(mine ? 'private' : 'creator', mine ? last.sortCreatedId : last.sortUpdatedId).catch(() => null);
    setBusy(false);
    if (next) setQuestions({ ...questions, [which]: once([...list, ...next.rows], idOf), [mine ? 'moreYours' : 'moreOthers']: !!next.next });
  };
  const end = useInfiniteScrollObserver({ onLoadMore: loadMore, hasMore: more, loading: busy, rootMargin: '320px' });
  const [searchId, search, searching] = useSearchController();
  const mine = new Set(questions?.yours.map(idOf));
  const rows = (items: CreatorQuestion[], yours: (id: string) => boolean) => (
      <ul className={styles.list}>
        {items.map((q) => {
          const inner = (
            <>
              {q.image && (
                // eslint-disable-next-line @next/next/no-img-element
                <img className={styles.qimg} src={q.image} alt="" loading="lazy" onError={(e) => { e.currentTarget.hidden = true; }} />
              )}
              <span className={styles.words}>
                <span className={styles.qtext}>{q.text}</span>
                <span className={styles.sub}>{[q.type && sentence(q.type), q.seconds ? t('cf_seconds', { n: String(q.seconds) }) : null].filter(Boolean).join(' · ')}</span>
                {yours(q.id) && <span className={styles.noteLink}>{t('cf_note_open')}</span>}
              </span>
              <ApprovalChip approval={q.approval} />
            </>
          );
          // Your own questions open their source and explanation (5.4e rule 1).
          return (
            <li key={q.id}>
              {yours(q.id) ? (
                <button type="button" className={`${styles.qrow} ${styles.qbutton}`} onClick={() => { search.close(); void nav.push('creator_question_note', { questionsId: q.id }); }}>{inner}</button>
              ) : (
                <div className={styles.qrow}>{inner}</div>
              )}
            </li>
          );
        })}
      </ul>
  );

  return (
    <>
    <Scaffold appBar={<Header title={t('cf_questions_title')} theme={theme} onBack={() => nav.pop()} position="static" actions={[{ icon: <SearchIcon />, onClick: search.open, ariaLabel: t('cf_questions_find') }]} />}>
      <div className={styles.page}>
        <div className={styles.lead}>
          <TopicPicture topic={topic?.name ?? ''} image={topic?.image} size={64} />
          <div className={styles.leadWords}>
            <h1 className={styles.leadTitle}>{topic?.name ?? ' '}</h1>
            <p className={styles.leadSub}>{t('cf_questions_lead')}</p>
          </div>
        </div>
        <MineOthers value={which} onPick={setPicked} />

        {failed && !questions ? (
          <div className={styles.state}>
            <p>{t('cf_load_failed')}</p>
            <button type="button" className={styles.quiet} onClick={() => { StateStack.core.resetDemand('secondary_flow', key); load(); }}>{t('try_again')}</button>
          </div>
        ) : questions === null ? (
          <div className={styles.skeleton} aria-hidden="true" />
        ) : list.length === 0 ? (
          <div className={styles.none}><TopicPicture topic={topic?.name ?? ''} image={topic?.image} size={120} /><h2>{t(which === 'yours' ? 'cf_questions_none' : 'cf_questions_empty')}</h2>{which === 'yours' && <p>{t('cf_questions_none_note')}</p>}</div>
        ) : (
          <>
            {rows(list, () => which === 'yours')}
            {more && <div ref={end} className={styles.more} role="status">{busy ? t('loading') : ''}</div>}
          </>
        )}
        <FloatingActionSpacer />
        <FloatingAction label={t('cf_add_question')} onClick={() => nav.push('creator_add_question', { topicsId })} align="center" wide />
      </div>
    </Scaffold>
    <FindIn name="creator-questions" id={searchId} isOpen={searching} onClose={search.close} held={questions} words={nameOf} idOf={idOf} kinds={KINDS} read={page}
      label={t('cf_questions_find')} none={t('cf_questions_no_match')}>
      {(found) => <div className={styles.found}>{rows(found, (id) => mine.has(id))}</div>}
    </FindIn>
    </>
  );
}
