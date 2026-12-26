'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, useObject } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { Avatar } from '@academix-admin/avatar';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserQuizCreatorCategoryModel } from '@/models/user-quiz-creator-category-model';
import { PaginateModel } from '@/models/paginate-model';
import styles from '../creator-flow.module.css';

/**
 * A category's topics (owner, 22 Dec 2026: web reaches the app's creator flow), as the app's topic
 * library: each topic with its picture, how many questions it has and how many are yours, and where
 * it stands in review; a topic opens its questions. Category arrives as an id (and an object when the
 * library had it), read from the database otherwise.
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
type Sections = { yours: CreatorTopic[]; others: CreatorTopic[]; moreYours: boolean; moreOthers: boolean };

const PAGE = 20;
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
  const providedObj = useObject<UserQuizCreatorCategoryModel>('creatorCategory', { global: true, scope: 'creator' });
  const provided = providedObj.isProvided ? providedObj.getter() : null;
  const [category, setCategory] = useState<{ name: string; image: string | null } | null>(
    provided?.topicCategoryId === categoryId ? { name: provided.topicCategoryIdentity, image: provided.topicCategoryImageUrl } : null,
  );
  const key = `creatorTopics:${categoryId}`;
  const [topics, demandTopics, setTopics] = useDemandState<Sections | null>(null, { key, scope: 'secondary_flow', deps: [lang] });
  const [failed, setFailed] = useState(false);
  const [busy, setBusy] = useState(false);

  // fetch_topics' types: your own are split by time (recent: changed in 7 days; favourite; private: the
  // rest), and `creator` is other people's. The app's topic library shows the same sections.
  const page = useCallback(async (type: string, after: string | null): Promise<CreatorTopic[] | null> => {
    const { data, error } = await supabaseBrowser.rpc('fetch_topics', {
      p_locale: lang, p_limit_by: PAGE, p_after_topics: new PaginateModel({ sortId: after }).toJson(), p_type: type, p_category_id: categoryId,
    });
    if (error) return null;
    return ((data ?? []) as Record<string, unknown>[]).map((r) => ({
      topicsId: String(r.topics_id), identity: String(r.topics_identity ?? ''), image: (r.topics_image as string) || null,
      approval: String(r.approval ?? ''), general: Number(r.general_questions ?? 0), yours: Number(r.user_created_question ?? 0),
      sortCreatedId: String(r.sort_created_id ?? ''), sortUpdatedId: String(r.sort_updated_id ?? ''),
    }));
  }, [lang, categoryId]);

  const load = useCallback(() => {
    setFailed(false);
    demandTopics(async ({ set }) => {
      const [recent, favourite, older, others] = await Promise.all([page('recent', null), page('favourite', null), page('private', null), page('creator', null)]);
      if (!recent || !favourite || !older || !others) { setFailed(true); return; }
      const seen = new Set<string>();
      const yours = [...recent, ...favourite, ...older].filter((x) => (seen.has(x.topicsId) ? false : (seen.add(x.topicsId), true)));
      set({ yours, others, moreYours: older.length === PAGE, moreOthers: others.length === PAGE });
    });
  }, [demandTopics, page]);

  useEffect(() => { if (userData) load(); }, [userData, load]);

  // The category's name and picture, from the database when it did not come with the tap.
  useEffect(() => {
    if (category || !userData) return;
    void (async () => {
      const { data } = await supabaseBrowser.rpc('get_category_by_id', { p_locale: lang, p_category_id: categoryId });
      const row = Array.isArray(data) ? data[0] : data;
      if (row) setCategory({ name: row.topic_category_identity ?? '', image: row.topic_category_image ?? null });
    })();
  }, [category, userData, lang, categoryId]);

  const loadMore = async (which: 'yours' | 'others') => {
    if (!topics || busy) return;
    setBusy(true);
    const list = topics[which];
    const after = which === 'yours' ? list[list.length - 1]?.sortCreatedId : list[list.length - 1]?.sortUpdatedId;
    const next = await page(which === 'yours' ? 'private' : 'creator', after ?? null);
    setBusy(false);
    if (!next) return;
    const merged = [...list, ...next.filter((n) => !list.some((x) => x.topicsId === n.topicsId))];
    setTopics(which === 'yours'
      ? { ...topics, yours: merged, moreYours: next.length === PAGE }
      : { ...topics, others: merged, moreOthers: next.length === PAGE });
  };

  const section = (title: string, list: CreatorTopic[], more: boolean, which: 'yours' | 'others') => list.length === 0 ? null : (
    <section className={styles.section} aria-label={title}>
      <h2 className={styles.sectionTitle}>{title}</h2>
      <ul className={styles.list}>
        {list.map((tp) => (
          <li key={tp.topicsId}>
            <button type="button" className={styles.row} onClick={() => open(tp)}>
              <Avatar src={tp.image} name={tp.identity} size={48} shape="rounded" alt="" />
              <span className={styles.words}>
                <span className={styles.title}>{tp.identity}</span>
                <span className={styles.sub}>{t(tp.general === 1 ? 'cf_topic_counts_one' : 'cf_topic_counts', { n: String(tp.general), yours: String(tp.yours) })}</span>
              </span>
              <ApprovalChip approval={tp.approval} />
              <svg className={styles.go} width="18" height="18" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
            </button>
          </li>
        ))}
      </ul>
      {more && <button type="button" className={styles.quiet} onClick={() => void loadMore(which)} disabled={busy}>{busy ? t('loading') : t('cf_more')}</button>}
    </section>
  );

  const open = (topic: CreatorTopic) => {
    nav.provideObject('creatorTopic', () => topic, { global: true, scope: 'creator' });
    nav.push('creator_questions', { topicsId: topic.topicsId });
  };

  return (
    <Scaffold appBar={<Header title={t('cf_topics_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <div className={styles.lead}>
          <Avatar src={category?.image} name={category?.name} size={56} shape="rounded" alt="" />
          <div className={styles.leadWords}>
            <h1 className={styles.leadTitle}>{category?.name ?? ' '}</h1>
            <p className={styles.leadSub}>{t('cf_topics_lead')}</p>
          </div>
        </div>

        {failed && !topics ? (
          <div className={styles.state}>
            <p>{t('cf_load_failed')}</p>
            <button type="button" className={styles.quiet} onClick={() => { StateStack.core.resetDemand('secondary_flow', key); load(); }}>{t('try_again')}</button>
          </div>
        ) : topics === null ? (
          <div className={styles.skeleton} aria-hidden="true" />
        ) : topics.yours.length + topics.others.length === 0 ? (
          <div className={styles.state}><p>{t('cf_topics_empty')}</p></div>
        ) : (
          <>
            {section(t('cf_yours'), topics.yours, topics.moreYours, 'yours')}
            {section(t('cf_others'), topics.others, topics.moreOthers, 'others')}
          </>
        )}
      </div>
    </Scaffold>
  );
}
