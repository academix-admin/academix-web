'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, useObject, usePageLifecycle } from '@academix-admin/navigation-stack';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { Header } from '@academix-admin/header';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { Avatar } from '@academix-admin/avatar';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { PaginateModel } from '@/models/paginate-model';
import { ApprovalChip, type CreatorTopic } from '../creator-topics/creator-topics';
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
type Sections = { yours: CreatorQuestion[]; others: CreatorQuestion[]; moreYours: boolean; moreOthers: boolean };

const PAGE = 20;

export default function CreatorQuestions({ topicsId }: { topicsId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('cf_questions_title'));
  const providedObj = useObject<CreatorTopic>('creatorTopic', { global: true, scope: 'creator' });
  const provided = providedObj.isProvided ? providedObj.getter() : null;
  const [topic, setTopic] = useState<{ name: string; image: string | null } | null>(
    provided?.topicsId === topicsId ? { name: provided.identity, image: provided.image } : null,
  );
  const key = `creatorQuestions:${topicsId}`;
  const [questions, demandQuestions, setQuestions] = useDemandState<Sections | null>(null, { key, scope: 'secondary_flow', deps: [lang] });
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);

  // fetch_questions' types: `private` is yours, `creator` other people's (as the app's question library).
  const page = useCallback(async (type: string, after: string | null): Promise<CreatorQuestion[] | null> => {
    const { data, error } = await supabaseBrowser.rpc('fetch_questions', {
      p_locale: lang, p_limit_by: PAGE, p_after_questions: new PaginateModel({ sortId: after }).toJson(), p_type: type, p_topic_id: topicsId,
    });
    if (error) return null;
    return ((data ?? []) as Record<string, any>[]).map((r) => ({
      id: String(r.questions_id), text: String(r.questions_text ?? ''), image: r.questions_image || null, approval: String(r.approval ?? ''),
      type: String(r.type_data?.question_type_identity ?? ''),
      seconds: Number(r.time_data?.question_time_value ?? 0),
      sortCreatedId: String(r.sort_created_id ?? ''), sortUpdatedId: String(r.sort_updated_id ?? ''),
    }));
  }, [lang, topicsId]);

  const load = useCallback(() => {
    setFailed(false);
    demandQuestions(async ({ set }) => {
      const [yours, others] = await Promise.all([page('private', null), page('creator', null)]);
      if (!yours || !others) { setFailed(true); return; }
      set({ yours, others, moreYours: yours.length === PAGE, moreOthers: others.length === PAGE });
    });
  }, [demandQuestions, page]);

  useEffect(() => { if (userData) load(); }, [userData, load]);
  // Back from adding a question: its list was marked stale, so this reads it again.
  usePageLifecycle(nav, { onResume: () => { if (userData) load(); } }, [userData, load]);

  useEffect(() => {
    if (topic || !userData) return;
    void (async () => {
      const { data } = await supabaseBrowser.rpc('get_topic_by_id', { p_locale: lang, p_topic_id: topicsId });
      if (data) setTopic({ name: data.topics_identity ?? '', image: data.topics_image ?? null });
    })();
  }, [topic, userData, lang, topicsId]);

  const loadMore = async (which: 'yours' | 'others') => {
    if (!questions || busy) return;
    setBusy(true);
    const list = questions[which];
    const after = which === 'yours' ? list[list.length - 1]?.sortCreatedId : list[list.length - 1]?.sortUpdatedId;
    const next = await page(which === 'yours' ? 'private' : 'creator', after ?? null);
    setBusy(false);
    if (!next) return;
    const merged = [...list, ...next.filter((n) => !list.some((x) => x.id === n.id))];
    setQuestions(which === 'yours'
      ? { ...questions, yours: merged, moreYours: next.length === PAGE }
      : { ...questions, others: merged, moreOthers: next.length === PAGE });
  };

  const section = (title: string, list: CreatorQuestion[], more: boolean, which: 'yours' | 'others') => list.length === 0 ? null : (
    <section className={styles.section} aria-label={title}>
      <h2 className={styles.sectionTitle}>{title}</h2>
      <ul className={styles.list}>
        {list.map((q) => {
          const inner = (
            <>
              {q.image && (
                // eslint-disable-next-line @next/next/no-img-element
                <img className={styles.qimg} src={q.image} alt="" loading="lazy" />
              )}
              <span className={styles.words}>
                <span className={styles.qtext}>{q.text}</span>
                <span className={styles.sub}>{[q.type, q.seconds ? t('cf_seconds', { n: String(q.seconds) }) : null].filter(Boolean).join(' · ')}</span>
                {which === 'yours' && <span className={styles.noteLink}>{t('cf_note_open')}</span>}
              </span>
              <ApprovalChip approval={q.approval} />
            </>
          );
          // Your own questions open their source and explanation (5.4e rule 1).
          return (
            <li key={q.id}>
              {which === 'yours' ? (
                <button type="button" className={`${styles.qrow} ${styles.qbutton}`} onClick={() => nav.push('creator_question_note', { questionsId: q.id })}>{inner}</button>
              ) : (
                <div className={styles.qrow}>{inner}</div>
              )}
            </li>
          );
        })}
      </ul>
      {more && <button type="button" className={styles.quiet} onClick={() => void loadMore(which)} disabled={busy}>{busy ? t('loading') : t('cf_more')}</button>}
    </section>
  );

  return (
    <Scaffold appBar={<Header title={t('cf_questions_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <div className={styles.lead}>
          <Avatar src={topic?.image} name={topic?.name} size={56} shape="rounded" alt="" />
          <div className={styles.leadWords}>
            <h1 className={styles.leadTitle}>{topic?.name ?? ' '}</h1>
            <p className={styles.leadSub}>{t('cf_questions_lead')}</p>
          </div>
        </div>

        {failed && !questions ? (
          <div className={styles.state}>
            <p>{t('cf_load_failed')}</p>
            <button type="button" className={styles.quiet} onClick={() => { StateStack.core.resetDemand('secondary_flow', key); load(); }}>{t('try_again')}</button>
          </div>
        ) : questions === null ? (
          <div className={styles.skeleton} aria-hidden="true" />
        ) : questions.yours.length + questions.others.length === 0 ? (
          <div className={styles.state}><p>{t('cf_questions_empty')}</p></div>
        ) : (
          <>
            {section(t('cf_yours'), questions.yours, questions.moreYours, 'yours')}
            {section(t('cf_others'), questions.others, questions.moreOthers, 'others')}
          </>
        )}
        <FloatingActionSpacer />
        <FloatingAction label={t('cf_add_question')} onClick={() => nav.push('creator_add_question', { topicsId })} align="center" wide className={styles.fab} />
      </div>
    </Scaffold>
  );
}
