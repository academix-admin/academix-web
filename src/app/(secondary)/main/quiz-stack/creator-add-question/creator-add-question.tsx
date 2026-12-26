'use client';

import { useEffect, useMemo, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips, Checkbox } from '@academix-admin/forms';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ensureSession } from '@/utils/checkers';
import { fetchWithTimeout } from '@/utils/timeout';
import { authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import styles from '../creator-flow.module.css';
import form from './creator-add-question.module.css';
import { questionAdded } from '@/lib/stacks/effects';

/**
 * Add a question (owner, 22 Dec 2026: web reaches the app's creator flow), as the app's question form:
 * the question, how it is answered (one choice, several, true or false, a value on a slider, a word to
 * fill in), its time, why the answer is right and its source (5.4e rule 1, saved with question_set_note
 * once the question is in), and optionally practice-only. The same rules as the app before it can be sent,
 * and the same API (`/prod/question`, called straight from the browser so the authorizer sees the
 * caller's country). The audience is the topic's. What the checker refuses comes back in words.
 */

const QUESTION_URL = 'https://zh7s3bsgyk.execute-api.eu-north-1.amazonaws.com/prod/question';
type QType = { id: string; identity: string; local: string };
type QTime = { id: string; seconds: number };
type Control = { control_key: string; control_value: boolean };
type Topic = { name: string; age: Control[]; country: Control[]; language: Control[]; gender: Control[] };
type Choice = { text: string; right: boolean };
type Draft = { question: string; options: { text: string; correct: boolean }[]; explanation: string; source_hint: string };

const ONE = 'QuestionType.one_choice', MANY = 'QuestionType.multiple_choice', TF = 'QuestionType.true_false',
  SLIDER = 'QuestionType.slider', GAP = 'QuestionType.fill_gap', REV = 'QuestionType.reverse';
const toOnline = (cs: Control[] | null | undefined) => (cs ?? []).map((c) => ({ id: c.control_key, value: !!c.control_value }));

export default function CreatorAddQuestion({ topicsId }: { topicsId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('aq2_title'));

  const [topic, setTopic] = useState<Topic | null>(null);
  const [types, setTypes] = useState<QType[]>([]);
  const [times, setTimes] = useState<QTime[]>([]);
  const [loadFailed, setLoadFailed] = useState(false);

  const [text, setText] = useState('');
  const [type, setType] = useState<string | null>(null);
  const [time, setTime] = useState<string | null>(null);
  const [choices, setChoices] = useState<Choice[]>([{ text: '', right: false }, { text: '', right: false }, { text: '', right: false }, { text: '', right: false }]);
  const [tfRight, setTfRight] = useState<number | null>(null);
  const [slider, setSlider] = useState({ min: '', max: '', unit: '', value: '' });
  const [gap, setGap] = useState('');
  const [practiceOnly, setPracticeOnly] = useState(false);
  // 5.4e rule 1: why the answer is right, and where it comes from; players see both after the quiz.
  const [explanation, setExplanation] = useState('');
  const [source, setSource] = useState('');
  const [tried, setTried] = useState(false);
  const [sending, setSending] = useState(false);
  const [refusal, setRefusal] = useState<string[] | null>(null);
  // R4 (owner, 23 Dec 2026): AI drafts, a person checks, edits and signs. A used draft needs the tick.
  const [drafts, setDrafts] = useState<Draft[] | null>(null);
  const [drafting, setDrafting] = useState(false);
  const [draftNote, setDraftNote] = useState<string | null>(null);
  const [sourceHint, setSourceHint] = useState<string | null>(null);
  const [aiUsed, setAiUsed] = useState(false);
  const [checked, setChecked] = useState(false);

  useEffect(() => {
    if (!userData) return;
    void (async () => {
      const [tp, ty, ti] = await Promise.all([
        supabaseBrowser.rpc('get_topic_by_id', { p_locale: lang, p_topic_id: topicsId }),
        supabaseBrowser.rpc('fetch_question_types', { p_locale: lang }),
        supabaseBrowser.rpc('fetch_question_time'),
      ]);
      if (tp.error || ty.error || ti.error || !tp.data) { setLoadFailed(true); return; }
      const d = tp.data;
      setTopic({ name: d.topics_identity ?? '', age: d.age_control ?? [], country: d.country_control ?? [], language: d.language_control ?? [], gender: d.gender_control ?? [] });
      const ts: QType[] = (ty.data ?? []).map((r: any) => ({ id: r.question_type_id, identity: r.question_type_identity, local: r.question_type_local_identity }));
      setTypes(ts);
      setType((cur) => cur ?? ts.find((x) => x.local === ONE)?.id ?? ts[0]?.id ?? null);
      const tm: QTime[] = (ti.data ?? []).map((r: any) => ({ id: r.question_time_id, seconds: Number(r.question_time_value) }));
      setTimes(tm);
      setTime((cur) => cur ?? tm.find((x) => x.seconds === 30)?.id ?? tm[0]?.id ?? null);
    })();
  }, [userData, lang, topicsId]);

  const local = types.find((x) => x.id === type)?.local ?? '';

  // The options as the API takes them (the app's OptionModel.toPromptJson), and what is still missing.
  const built = useMemo(() => {
    const plain = (option: string, right: boolean, i: number) => ({ id: i, option, is_correct: right, min: null, max: null, unit: null });
    if (local === ONE || local === MANY || local === REV) {
      const filled = choices.filter((c) => c.text.trim());
      return filled.map((c, i) => plain(c.text.trim(), c.right, i));
    }
    if (local === TF) return [plain(t('aq2_true'), tfRight === 0, 0), plain(t('aq2_false'), tfRight === 1, 1)];
    if (local === SLIDER) {
      const min = Number(slider.min), max = Number(slider.max);
      return [{ id: 0, option: slider.value.trim(), is_correct: true, min: Number.isFinite(min) ? min : null, max: Number.isFinite(max) ? max : null, unit: slider.unit.trim() || null }];
    }
    if (local === GAP) return [plain(gap.trim(), true, 0)];
    return [];
  }, [local, choices, tfRight, slider, gap, t]);

  const problem = useMemo((): string | null => {
    if (!text.trim()) return t('aq2_need_text');
    if (!type) return t('aq2_need_type');
    if (!time) return t('aq2_need_time');
    const opts = built.map((o) => String(o.option).toLowerCase());
    if (local === ONE || local === MANY || local === REV) {
      if (built.length < 4) return t('aq2_need_four');
      const right = built.filter((o) => o.is_correct).length;
      if (local === ONE && right !== 1) return t('aq2_need_one_right');
      if (local === MANY && right < 2) return t('aq2_need_two_right');
      if (local === REV && right !== 1) return t('aq2_need_one_wrong');
    }
    if (local === TF && tfRight === null) return t('aq2_need_tf');
    if (local === SLIDER) {
      const min = Number(slider.min), max = Number(slider.max), v = Number(slider.value);
      if (slider.min === '' || slider.max === '' || !(max > min)) return t('aq2_need_range');
      if (slider.value === '' || !(v >= min && v <= max)) return t('aq2_need_value');
    }
    if (local === GAP && !gap.trim()) return t('aq2_need_answer');
    if (new Set(opts).size !== opts.length) return t('aq2_same_options');
    if (explanation.trim().length < 10) return t('aq2_need_explanation');
    if (source.trim().length < 4) return t('aq2_need_source');
    if (aiUsed && !checked) return t('aq2_need_checked');
    return null;
  }, [text, type, time, built, local, tfRight, slider, gap, explanation, source, aiUsed, checked, t]);

  const draft = async () => {
    setDraftNote(null);
    setDrafting(true);
    try {
      const jwt = await ensureSession();
      if (!jwt) { setDraftNote(t('aq2_signed_out')); return; }
      const res = await fetchWithTimeout(QUESTION_URL, {
        method: 'POST',
        headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ action: 'draft', topicsId, count: 3, locale: lang }),
      }, 60000);
      const body = await res.json().catch(() => ({}));
      const s = String(body?.status ?? 'error');
      if (s === 'Draft.ok' && Array.isArray(body.drafts)) { setDrafts(body.drafts as Draft[]); return; }
      setDraftNote(t(({ 'Draft.limit': 'aq2_draft_limit', 'Draft.not_allowed': 'aq2_draft_not_allowed', 'Draft.none': 'aq2_draft_none' } as Record<string, string>)[s] ?? 'aq2_draft_failed'));
    } catch {
      setDraftNote(t('aq2_draft_failed'));
    } finally {
      setDrafting(false);
    }
  };

  const applyDraft = (d: Draft) => {
    const one = types.find((x) => x.local === ONE)?.id;
    if (one) setType(one);
    setText(d.question);
    setChoices(d.options.map((o) => ({ text: o.text, right: o.correct })));
    setExplanation(d.explanation);
    setSourceHint(d.source_hint || null);
    setAiUsed(true);
    setChecked(false);
    setDrafts(null);
  };

  const reasons = (codes: string[]): string[] => {
    const q = text.trim().length > 40 ? `${text.trim().slice(0, 40)}…` : text.trim();
    const known = codes.filter((c) => /^R[0-9]$/.test(c));
    return (known.length ? known : ['R0']).map((c) => t(`aq2_reason_${c}`, { topic: topic?.name ?? '', question: q }));
  };

  const send = async () => {
    setTried(true);
    setRefusal(null);
    if (problem || sending || !topic) return;
    setSending(true);
    try {
      const jwt = await ensureSession();
      if (!jwt) { setRefusal([t('aq2_signed_out')]); return; }
      const res = await fetchWithTimeout(QUESTION_URL, {
        method: 'POST',
        headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          locale: lang, topicsId, questionText: text.trim(), options: built, timeId: time, typeId: type,
          languageControl: toOnline(topic.language), ageControl: toOnline(topic.age), genderControl: toOnline(topic.gender), countryControl: toOnline(topic.country),
        }),
      }, 60000);
      const body = await res.json().catch(() => ({}));
      if (!res.ok) { setRefusal([t('aq2_failed')]); return; }
      if (body?.status === 'ContentSubmission.exists') { setRefusal([t('aq2_exists')]); return; }
      if (body?.response && body.response.verified === false) {
        const list = reasons(Array.isArray(body.response.violated) ? body.response.violated : []);
        if (body.response.suggested) list.push(t('aq2_suggested', { text: String(body.response.suggested) }));
        setRefusal(list);
        return;
      }
      const id = body?.questions_details?.questions_id;
      if (id) {
        await supabaseBrowser.rpc('question_set_note', { p_locale: lang, p_questions_id: id, p_explanation: explanation.trim(), p_source: source.trim() });
      }
      if (practiceOnly && id) await supabaseBrowser.rpc('practice_mark_question', { p_locale: lang, p_question_id: id });
      if (id) questionAdded(topicsId, { id: String(id), text: text.trim(), type: types.find((x) => x.id === type)?.identity ?? '', seconds: Number(times.find((x) => x.id === time)?.seconds ?? 0) });
      nav.pop();
    } catch {
      setRefusal([t('aq2_failed')]);
    } finally {
      setSending(false);
    }
  };

  const chips = { root: form.chipsRoot, label: form.label, group: form.chips, chip: form.chip, chipSelected: form.chipOn };
  const setChoice = (i: number, patch: Partial<Choice>) => setChoices(choices.map((c, j) => (j === i ? { ...c, ...patch } : (local === ONE || local === REV) && patch.right ? { ...c, right: false } : c)));

  return (
    <Scaffold appBar={<Header title={t('aq2_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {loadFailed ? (
          <div className={styles.state}><p>{t('cf_load_failed')}</p></div>
        ) : !topic ? (
          <div className={styles.skeleton} aria-hidden="true" />
        ) : (
          <form className={form.form} onSubmit={(e) => { e.preventDefault(); void send(); }}>
            <p className={styles.leadSub}>{t('aq2_in_topic', { topic: topic.name })}</p>

            <section className={form.draftCard} aria-live="polite">
              <div className={form.draftHead}>
                <span className={form.draftWords}>
                  <span className={form.practiceTitle}>{t('aq2_draft_title')}</span>
                  <span className={form.practiceBody}>{t('aq2_draft_body')}</span>
                </span>
                <button type="button" className={form.draftButton} onClick={() => void draft()} disabled={drafting}>
                  {drafting ? t('aq2_drafting') : drafts ? t('aq2_draft_again') : t('aq2_draft')}
                </button>
              </div>
              {draftNote && <p className={form.practiceBody}>{draftNote}</p>}
              {drafts && (
                <ul className={form.draftList}>
                  {drafts.map((d, i) => (
                    <li key={i} className={form.draftItem}>
                      <span className={form.draftQ}>{d.question}</span>
                      <span className={form.practiceBody}>{t('aq2_draft_answer', { answer: d.options.find((o) => o.correct)?.text ?? '' })}</span>
                      <button type="button" className={form.link} onClick={() => applyDraft(d)}>{t('aq2_draft_use')}</button>
                    </li>
                  ))}
                </ul>
              )}
            </section>

            <label className={form.block}>
              <span className={form.label}>{t('aq2_question')}</span>
              <textarea className={form.textarea} value={text} onChange={(e) => setText(e.target.value)} rows={3} maxLength={300}
                placeholder={t('aq2_question_hint')} aria-invalid={tried && !text.trim()} />
            </label>

            <ChoiceChips<string> label={t('aq2_type')} options={types.map((x) => ({ value: x.id, label: x.identity }))} value={type} onChange={setType} classNames={chips} />

            {(local === ONE || local === MANY || local === REV) && (
              <div className={form.block}>
                <span className={form.label}>{local === ONE ? t('aq2_options_one') : local === REV ? t('aq2_options_reverse') : t('aq2_options_many')}</span>
                {choices.map((c, i) => (
                  <div key={i} className={form.choice}>
                    <TextInput id={`aq2-opt-${i}`} name={`aq2-opt-${i}`} value={c.text} onChange={(v) => setChoice(i, { text: v })} maxLength={120}
                      hint={t('aq2_option_n', { n: String(i + 1) })}
                      suffix={
                        <button type="button" className={c.right ? `${form.right} ${form.rightOn}` : form.right} aria-pressed={c.right}
                          onClick={() => setChoice(i, { right: !c.right })}>{local === REV ? (c.right ? t('aq2_is_wrong') : t('aq2_mark_wrong')) : c.right ? t('aq2_is_right') : t('aq2_mark_right')}</button>
                      }
                      classNames={authFieldClasses('default')} />
                    {choices.length > 4 && (
                      <button type="button" className={form.remove} aria-label={t('aq2_remove_option')} onClick={() => setChoices(choices.filter((_, j) => j !== i))}>×</button>
                    )}
                  </div>
                ))}
                {choices.length < 6 && <button type="button" className={form.link} onClick={() => setChoices([...choices, { text: '', right: false }])}>{t('aq2_add_option')}</button>}
              </div>
            )}

            {local === TF && (
              <ChoiceChips<number> label={t('aq2_tf_which')} options={[{ value: 0, label: t('aq2_true') }, { value: 1, label: t('aq2_false') }]} value={tfRight} onChange={setTfRight} classNames={chips} />
            )}

            {local === SLIDER && (
              <div className={form.block}>
                <span className={form.label}>{t('aq2_slider')}</span>
                <div className={form.grid}>
                  <TextInput id="aq2-min" name="aq2-min" label={t('aq2_min')} value={slider.min} onChange={(v) => setSlider({ ...slider, min: v })} keyboardType="decimal" classNames={authFieldClasses('default')} />
                  <TextInput id="aq2-max" name="aq2-max" label={t('aq2_max')} value={slider.max} onChange={(v) => setSlider({ ...slider, max: v })} keyboardType="decimal" classNames={authFieldClasses('default')} />
                  <TextInput id="aq2-value" name="aq2-value" label={t('aq2_value')} value={slider.value} onChange={(v) => setSlider({ ...slider, value: v })} keyboardType="decimal" classNames={authFieldClasses('default')} />
                  <TextInput id="aq2-unit" name="aq2-unit" label={t('aq2_unit')} value={slider.unit} onChange={(v) => setSlider({ ...slider, unit: v })} maxLength={12} classNames={authFieldClasses('default')} />
                </div>
              </div>
            )}

            {local === GAP && (
              <TextInput id="aq2-gap" name="aq2-gap" label={t('aq2_gap')} hint={t('aq2_gap_hint')} value={gap} onChange={setGap} maxLength={60} classNames={authFieldClasses('default')} />
            )}

            <ChoiceChips<string> label={t('aq2_time')} options={times.map((x) => ({ value: x.id, label: t('cf_seconds', { n: String(x.seconds) }) }))} value={time} onChange={setTime} classNames={chips} />

            <label className={form.block}>
              <span className={form.label}>{t('aq2_explanation')}</span>
              <textarea className={form.textarea} value={explanation} onChange={(e) => setExplanation(e.target.value)} rows={2} maxLength={240}
                placeholder={t('aq2_explanation_hint')} aria-invalid={tried && explanation.trim().length < 10} />
            </label>
            <TextInput id="aq2-source" name="aq2-source" label={t('aq2_source')} hint={sourceHint ? t('aq2_source_check', { hint: sourceHint }) : t('aq2_source_hint')} value={source} onChange={setSource}
              maxLength={300} classNames={authFieldClasses('default')} />

            {aiUsed && (
              <div className={form.practice}>
                <Checkbox checked={checked} onChange={setChecked} classNames={{ label: form.checkLabel, input: form.checkInput }}>
                  <span className={form.practiceWords}>
                    <span className={form.practiceTitle}>{t('aq2_checked')}</span>
                    <span className={form.practiceBody}>{t('aq2_checked_body')}</span>
                  </span>
                </Checkbox>
              </div>
            )}

            <div className={form.practice}>
              <Checkbox checked={practiceOnly} onChange={setPracticeOnly} classNames={{ label: form.checkLabel, input: form.checkInput }}>
                <span className={form.practiceWords}>
                  <span className={form.practiceTitle}>{t('aq2_practice')}</span>
                  <span className={form.practiceBody}>{t('aq2_practice_body')}</span>
                </span>
              </Checkbox>
            </div>

            <p className={form.audience}>{t('aq2_audience')}</p>

            {tried && problem && <p className={form.problem} role="alert">{problem}</p>}
            {refusal && (
              <div className={form.refusal} role="alert">
                <p className={form.refusalTitle}>{t('aq2_refused')}</p>
                <ul>{refusal.map((r, i) => <li key={i}>{r}</li>)}</ul>
              </div>
            )}
            <button type="submit" hidden aria-hidden="true" tabIndex={-1} />
            <FloatingActionSpacer />
          </form>
        )}
        {topic && (
          <FloatingAction label={sending ? t('aq2_sending') : t('aq2_send')} onClick={() => void send()} align="center" wide loading={sending} className={form.fab} />
        )}
      </div>
    </Scaffold>
  );
}
