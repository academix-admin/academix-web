'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips } from '@academix-admin/forms';
import { useDemandState } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { notSaved } from '@/lib/report-error';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ensureSession } from '@/utils/checkers';
import { fetchWithTimeout } from '@/utils/timeout';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import Steps, { type Step } from '@/components/Steps/Steps';
import PicturePicker from '@/components/PicturePicker/PicturePicker';
import FeedScene from '@/components/FeedScene/FeedScene';
import { CheckCircleIcon } from '@/components/Icons/Icons';
import { topicScene } from '@/lib/feed/topic-scene';
import { categoryAdded, keepHeld, topicAdded } from '@/lib/stacks/effects';
import { UserQuizCreatorCategoryModel, type BackendCreatorCategoryRow } from '@/models/user-quiz-creator-category-model';
import { useCategory } from '../creator-topics/use-category';
import type { CreatorTopic } from '../creator-topics/creator-topics';
import flow from '../creator-flow.module.css';
import form from '../creator-add-question/creator-add-question.module.css';
import styles from './creator-add-topic.module.css';
import { AGES, audience, canNarrow, EMPTY_TOPIC, NAME_MAX, nameProblem, reasons, tidy, type Audience, type Control, type TopicDraft } from './topic-rules';
import { useStepBack } from '@/hooks/useStepBack';

/**
 * Add a topic, or a category (owner, 26 Dec 2026: the data entry pages): its name, its picture, then one last look with who may
 * see it. A name that is already there is said while they type, before anything is sent. With `categoryId` it is a topic in that
 * category; without one it is a new category. Sent to the content service straight from the browser, so the authorizer sees the
 * caller's country; the picture is saved right after, and offered again if it did not save.
 */
const API = 'https://zh7s3bsgyk.execute-api.eu-north-1.amazonaws.com/prod/';

export default function CreatorAddTopic({ categoryId }: { categoryId?: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const kind = categoryId ? 'topic' : 'category';
  const title = t(`nt_title_${kind}`);
  nav.title(title);
  const usersId = userData?.usersId ?? 'none';
  const { category, shown, failed: noCategory, load: loadCategory } = useCategory(categoryId);

  // A category has no parent: the countries we are open in are its widest audience. The rest is open unless said otherwise.
  const [countries, demandCountries] = useDemandState<Control[] | 'failed' | null>(null, { key: `controlCountries:${lang}`, scope: 'secondary_flow', deps: [lang] });
  const loadCountries = useCallback(() => demandCountries(async ({ get, set }) => {
    const { data, error } = await supabaseBrowser.rpc('get_fresh_control_details', { control_type: 'Control.country', p_locale: lang });
    set(error || !data ? keepHeld(get()) : (data as Control[]), { override: true });
  }), [demandCountries, lang]);
  useEffect(() => { if (userData && !categoryId) loadCountries(); }, [userData, categoryId, loadCountries]);

  const [d, , setD] = useDemandState<TopicDraft>(EMPTY_TOPIC, { key: `topic-draft:${usersId}:${categoryId ?? 'category'}`, scope: 'secondary_flow', deps: [usersId, categoryId] });
  const [problem, setProblem] = useState<string | null>(null);
  const put = useCallback((patch: Partial<TopicDraft>) => { setD((p) => ({ ...p, ...patch })); setProblem(null); }, [setD]);
  const [busy, setBusy] = useState(false);
  const [saving, setSaving] = useState(false);

  // Already there? Asked once they pause, so nobody finishes the form for a name that is taken.
  const name = tidy(d.name);
  const [taken, setTaken] = useState<string | null>(null);
  const asked = useRef('');
  asked.current = name;
  useEffect(() => {
    if (!userData || nameProblem(name)) return;
    const wait = setTimeout(async () => {
      const args = { p_name: name, p_user_id: null, p_public: true, p_locale: lang };
      const { data } = await supabaseBrowser.rpc(categoryId ? 'get_topic_exists' : 'get_category_exists', categoryId ? { ...args, p_category_id: categoryId } : args);
      if (asked.current === name && data?.exists === true) setTaken(name);
    }, 450);
    return () => clearTimeout(wait);
  }, [name, categoryId, lang, userData]);

  const open = (id: string) => { setD(EMPTY_TOPIC); void nav.replace(categoryId ? 'creator_questions' : 'creator_topics', categoryId ? { topicsId: id } : { categoryId: id }); };
  const savePicture = async (id: string) => {
    if (!d.image) return true;
    const { data, error } = await (categoryId
      ? supabaseBrowser.rpc('update_topic_image', { p_locale: lang, p_topic_id: id, p_image_path: d.image })
      : supabaseBrowser.rpc('update_category_image', { p_locale: lang, p_category_id: id, p_image_path: d.image }));
    return !error && data === true;
  };

  // Who it can reach at most: its category's people, or for a category everybody where we are open.
  const parent: Audience | null = categoryId ? category : countries && countries !== 'failed' ? { age: Array.from({ length: 121 }, (_, i) => ({ control_key: String(i), control_value: true })), country: countries, language: [], gender: [] } : null;
  const myIso = userData?.countryTable?.countryTwoIsoCode ?? null, narrow = canNarrow(parent, myIso);

  /** The new topic, for the list it is now in and the page it opens. */
  const tell = (id: string, image: string | null, sortCreatedId = '', sortUpdatedId = '') => {
    const topic: CreatorTopic = { topicsId: id, identity: name, image, approval: 'Approval.open', general: 0, yours: 0, sortCreatedId, sortUpdatedId };
    topicAdded(categoryId as string, topic);
    nav.provideObject('creatorTopic', () => topic, { global: true, scope: 'creator' });
  };
  const send = async () => {
    if (busy || !parent) return;
    setBusy(true); setProblem(null);
    try {
      const jwt = await ensureSession();
      if (!jwt) { setProblem(t('aq2_signed_out')); setBusy(false); return; }
      const res = await fetchWithTimeout(API + kind, {
        method: 'POST', headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ locale: lang, ...(categoryId ? { categoryId, topicsName: name } : { categoryName: name }), ...audience(parent, d, myIso) }),
      }, 60000);
      const r = await res.json().catch(() => ({}));
      const made = categoryId ? r.topics_details : r.category_details;
      const id = made?.[categoryId ? 'topics_id' : 'topic_category_id'];
      if (r.status === 'ContentSubmission.exists') { setTaken(name); setProblem(t(`nt_exists_${kind}`)); }
      else if (r.response?.verified === false) {
        const lines = reasons(r.response.violated).map((c) => t(`nt_reason_${c === 'R5' ? `R5_${kind}` : c}`, { name, parent: shown?.name ?? '' }));
        setProblem([...lines, ...(r.response.suggested ? [t('aq2_suggested', { text: String(r.response.suggested) })] : [])].join(' '));
      } else if (!res.ok || !id) setProblem(t({ blocked: 'nt_blocked', busy: 'aq2_busy', failed: `nt_failed_${kind}` }[notSaved(kind, res.status, r)]));
      else {
        const kept = await savePicture(String(id)).catch(() => false);
        const image = kept ? d.image || null : null;
        if (categoryId) {
          tell(String(id), image, String(made.sort_created_id ?? ''), String(made.sort_updated_id ?? ''));
        } else {
          const model = new UserQuizCreatorCategoryModel({ ...(made as BackendCreatorCategoryRow), topic_category_image: image });
          categoryAdded(model);
          nav.provideObject('creatorCategory', () => model, { global: true, scope: 'creator' });
        }
        if (kept) open(String(id)); else put({ unsaved: String(id) });
      }
    } catch { setProblem(t(`nt_failed_${kind}`)); }
    setBusy(false);
  };
  const again = async () => {
    if (busy || !d.unsaved) return;
    setBusy(true);
    const id = d.unsaved;
    if (await savePicture(id).catch(() => false)) {
      if (categoryId) tell(id, d.image); else categoryAdded({ topicCategoryId: id, topicCategoryImageUrl: d.image });
      open(id);
    }
    setBusy(false);
  };

  const missing = nameProblem(d.name), here = taken !== null && taken.toLowerCase() === name.toLowerCase();
  const chip = { root: form.chipsRoot, group: form.chips, chip: form.chip, chipSelected: form.chipOn };
  const steps: Step[] = [
    { id: 'name', name: t('nt_s_name'), title: t(`nt_q_name_${kind}`), note: categoryId ? shown?.name && t('nt_in', { category: shown.name }) : t('nt_n_name_category'),
      ready: !missing && !here, said: here, problem: t(here ? `nt_exists_${kind}` : 'nt_need_name'), summary: name,
      body: <TextInput id="nt-name" name="nt-name" value={d.name} onChange={(v) => put({ name: v })} maxLength={NAME_MAX} hint={t(`nt_eg_${kind}`)} aria-label={t('nt_s_name')} autoCapitalize="words"
        helperText={t(here ? `nt_exists_${kind}` : 'nt_name_rule')} classNames={authFieldClasses(here ? 'error' : 'default')} /> },
    { id: 'picture', name: t('ads_s_picture'), title: t('nt_q_picture'), note: t('nt_n_picture'), ready: !saving, problem: t('pic_saving'), summary: t(d.image ? 'ads_picture_added' : 'nt_drawing'),
      body: <PicturePicker value={d.image || null} onChange={(url) => put({ image: url ?? '' })} onBusy={setSaving} label={t('pic_add')} note={t('pic_add_note')} /> },
    { id: 'who', name: t('ads_s_who'), title: t('nt_q_who'), optional: true, ready: true, summary: `${d.minAge ? `${d.minAge}+` : t('ads_age_all')}${narrow && d.myCountry ? `, ${t('ads_my_country').toLowerCase()}` : ''}`,
      body: <div className={form.section}>
        <ChoiceChips<number> label={t('ads_age')} options={AGES.map((a) => ({ value: a, label: a === 0 ? t('ads_age_all') : `${a}+` }))} value={d.minAge} onChange={(v) => put({ minAge: v })} classNames={chip} />
        {narrow && <label className={form.switchRow}>
          <span className={form.words}><b>{t('ads_my_country')}</b><span>{t('nt_country_note')}</span></span>
          <input type="checkbox" role="switch" className={form.switch} checked={d.myCountry} onChange={(e) => put({ myCountry: e.target.checked })} />
        </label>}
      </div> },
  ];
  const LAST = steps.length;

  const preview = (
    <figure className={styles.card}>
      <div className={styles.picture}>
        {/* eslint-disable-next-line @next/next/no-img-element -- the writer's own stored picture */}
        {d.image ? <img src={d.image} alt="" /> : <FeedScene scene={topicScene(name || shown?.name)} still />}
      </div>
      <figcaption>
        {categoryId && shown?.name && <span>{shown.name}</span>}
        <b>{name || t(`nt_eg_${kind}`)}</b>
      </figcaption>
    </figure>
  );

  const back = useStepBack(d.unsaved || d.at === 0 ? null : d.at, () => {
    if (d.unsaved || d.at === 0) { void nav.pop(); return; }
    put({ at: steps[d.at]?.optional ? LAST : d.at >= LAST ? steps.map((s) => !s.optional).lastIndexOf(true) : d.at - 1 });
  });
  const failed = categoryId ? noCategory : countries === 'failed', ready = categoryId ? !!category : !!countries;
  return (
    <Scaffold appBar={<Header title={title} theme={theme} onBack={back} position="static" />}>
      {d.unsaved ? (
        <div className={form.half} role="status">
          <CheckCircleIcon size={56} aria-hidden="true" />
          <h2>{t('nt_sent')}</h2>
          <p>{t('nt_half')}</p>
          <button type="button" className={form.primary} onClick={() => void again()} disabled={busy} aria-busy={busy}>{t('try_again')}</button>
          <button type="button" className={form.plain} onClick={() => open(d.unsaved as string)} disabled={busy}>{t('nt_leave')}</button>
        </div>
      ) : failed ? (
        <div className={flow.state}><p>{t('cf_load_failed')}</p><button type="button" className={form.plain} onClick={categoryId ? loadCategory : loadCountries}>{t('try_again')}</button></div>
      ) : !ready ? (
        <div className={flow.page}><div className={flow.skeleton} aria-hidden="true" /></div>
      ) : (
        <Steps steps={steps} at={Math.min(d.at, LAST)} onAt={(at) => put({ at })} preview={preview} lastTitle={t('nt_l_title')} lastNote={t('nt_l_note')} error={problem}
          finish={{ label: t(`nt_send_${kind}`), run: () => void send() }} finishing={busy} blocked={saving} />
      )}
    </Scaffold>
  );
}
