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
import Steps, { ChoiceTiles, type Step } from '@/components/Steps/Steps';
import PicturePicker from '@/components/PicturePicker/PicturePicker';
import Room from '@/components/Room/Room';
import { CAPS } from '@/lib/word-caps';
import PictureButton from '@/components/PicturePicker/PictureButton';
import { AddIcon, CheckCircleIcon, CheckIcon, CloseIcon, TipIcon } from '@/components/Icons/Icons';
import { keepHeld, questionAdded } from '@/lib/stacks/effects';
import styles from '../creator-flow.module.css';
import form from './creator-add-question.module.css';
import TypePicture from './TypePicture';
import { answersProblem, builtOptions, EMPTY, listed, markRight, optionPictures, sentence, TYPES, whyProblem, withType, type Choice, type QuestionDraft, type QuestionType, type Unsaved } from './question-rules';
import { useStepBack } from '@/hooks/useStepBack';

/**
 * Write a question (owner, 22 Dec 2026; one question a screen, 26 Dec 2026): what you ask, its picture, how it is answered, the
 * answers, why that is right and where it comes from (5.4e rule 1), then one last look as a player will see it. Time and
 * practice-only already have good answers and open from there. What was typed is kept until it is sent.
 * It is sent to `/prod/question` straight from the browser, so the authorizer sees the caller's country; the audience is the
 * topic's; what the checker refuses comes back in words. Its note, pictures and practice mark are saved right after, and what
 * did not save is offered again: the question itself is never sent twice.
 */

const QUESTION_URL = 'https://zh7s3bsgyk.execute-api.eu-north-1.amazonaws.com/prod/question';
type Control = { control_key: string; control_value: boolean };
type Setup = {
  topic: string; age: Control[]; country: Control[]; language: Control[]; gender: Control[];
  types: { id: string; name: string; type: QuestionType }[]; times: { id: string; seconds: number }[];
};
type Idea = { question: string; options: { text: string; correct: boolean }[]; explanation: string; source_hint: string };
const toOnline = (cs: Control[]) => cs.map((c) => ({ id: c.control_key, value: !!c.control_value }));
// A tap on a button just below a focused field loses its click on phones (navigation-stack's keyboard handling; USAGE_PATTERN Gaps).
const keepFocus = (e: React.MouseEvent) => e.preventDefault();

async function ask(body: object): Promise<{ ok: boolean; code: number; body: any } | null> {
  const jwt = await ensureSession();
  if (!jwt) return null;
  const res = await fetchWithTimeout(QUESTION_URL, { method: 'POST', headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) }, 60000);
  return { ok: res.ok, code: res.status, body: await res.json().catch(() => ({})) };
}

export default function CreatorAddQuestion({ topicsId }: { topicsId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('aq2_title'));
  const usersId = userData?.usersId ?? 'none';

  const [setup, demandSetup] = useDemandState<Setup | 'failed' | null>(null, { key: `questionSetup:${topicsId}:${lang}`, scope: 'secondary_flow', deps: [topicsId, lang] });
  const load = useCallback(() => demandSetup(async ({ get, set }) => {
    const [tp, ty, ti] = await Promise.all([
      supabaseBrowser.rpc('get_topic_by_id', { p_locale: lang, p_topic_id: topicsId }),
      supabaseBrowser.rpc('fetch_question_types', { p_locale: lang }),
      supabaseBrowser.rpc('fetch_question_time'),
    ]);
    if (tp.error || ty.error || ti.error || !tp.data) { set(keepHeld(get())); return; }
    const d = tp.data, types = (ty.data ?? []).map((r: any) => ({ id: r.question_type_id, name: sentence(String(r.question_type_identity ?? '')), type: String(r.question_type_local_identity).split('.').pop() }));
    set({
      topic: d.topics_identity ?? '', age: d.age_control ?? [], country: d.country_control ?? [], language: d.language_control ?? [], gender: d.gender_control ?? [],
      types: TYPES.flatMap((x) => types.filter((y: any) => y.type === x)),
      times: (ti.data ?? []).map((r: any) => ({ id: r.question_time_id, seconds: Number(r.question_time_value) })),
    }, { override: true });
  }), [demandSetup, lang, topicsId]);
  useEffect(() => { if (userData) load(); }, [userData, load]);

  const [d, , setD] = useDemandState<QuestionDraft>(EMPTY, { key: `question-draft:${usersId}:${topicsId}`, scope: 'secondary_flow', deps: [usersId, topicsId] });
  const [problem, setProblem] = useState<string | null>(null);
  const change = useCallback((f: (d: QuestionDraft) => QuestionDraft) => { setD((prev) => f(prev)); setProblem(null); }, [setD]);
  const put = useCallback((patch: Partial<QuestionDraft>) => change((prev) => ({ ...prev, ...patch })), [change]);
  const [busy, setBusy] = useState(false);
  const [saving, setSaving] = useState(0);              // pictures on their way
  const mainBusy = useRef(false);
  const onMainBusy = useCallback((b: boolean) => { if (b !== mainBusy.current) { mainBusy.current = b; setSaving((n) => n + (b ? 1 : -1)); } }, []);

  // R4 (owner, 23 Dec 2026): AI drafts, a person checks, edits and signs.
  const [ideas, setIdeas] = useState<Idea[] | null>(null);
  const [thinking, setThinking] = useState(false);
  const [ideaNote, setIdeaNote] = useState<string | null>(null);
  const think = async () => {
    setIdeaNote(null); setThinking(true);
    try {
      const r = await ask({ action: 'draft', topicsId, count: 3, locale: lang });
      const s = String(r?.body?.status ?? 'error');
      if (!r) setIdeaNote(t('aq2_signed_out'));
      else if (s === 'Draft.ok' && Array.isArray(r.body.drafts)) setIdeas(r.body.drafts as Idea[]);
      else setIdeaNote(t(({ 'Draft.limit': 'aq2_draft_limit', 'Draft.not_allowed': 'aq2_draft_not_allowed', 'Draft.none': 'aq2_draft_none' } as Record<string, string>)[s] ?? 'aq2_draft_failed'));
    } catch { setIdeaNote(t('aq2_draft_failed')); }
    setThinking(false);
  };
  const takeIdea = (i: Idea) => {
    put({ text: i.question, type: 'one_choice', choices: i.options.map((o) => ({ text: o.text, right: o.correct, image: '' })), why: i.explanation, hint: i.source_hint || '', ai: true, checked: false });
    setIdeas(null);
  };

  const ready = setup !== null && setup !== 'failed' ? setup : null;
  const time = ready ? ready.times.find((x) => x.id === d.time) ?? ready.times.find((x) => x.seconds >= 30) ?? ready.times[0] ?? null : null;
  const kind = ready?.types.find((x) => x.type === d.type) ?? null;

  const refused = (codes: string[], suggested?: string): string => {
    const q = d.text.trim().length > 40 ? `${d.text.trim().slice(0, 40)}…` : d.text.trim();
    const known = codes.filter((c) => /^R[0-9]$/.test(c));
    const lines = (known.length ? known : ['R0']).map((c) => t(`aq2_reason_${c}`, { topic: ready?.topic ?? '', question: q }));
    if (suggested) lines.push(t('aq2_suggested', { text: suggested }));
    return lines.join(' ');
  };

  /** Its note, pictures and practice mark; answers what still has not saved. */
  const saveRest = async (u: Unsaved): Promise<Unsaved> => {
    const fine = async (name: string, args: object, yes: (data: any) => boolean) => { const r = await supabaseBrowser.rpc(name, { p_locale: lang, ...args }); return !r.error && yes(r.data); };
    const [note, image, options, practice] = await Promise.all([
      u.note ? fine('question_set_note', { p_questions_id: u.id, p_explanation: d.why.trim(), p_source: d.source.trim() }, (r) => r?.status === 'Note.saved') : true,
      u.image ? fine('update_question_image', { p_question_id: u.id, p_image_path: d.image }, (r) => r === true) : true,
      Promise.all(u.options.map(async (o) => ((await fine('update_option_image', { p_option_id: o.id, p_image_path: o.image }, (r) => r === true)) ? null : o))),
      u.practice ? fine('practice_mark_question', { p_question_id: u.id }, () => true) : true,
    ]);
    return { id: u.id, note: !note, image: !image, options: options.filter((o) => o !== null), practice: !practice };
  };
  const settle = async (u: Unsaved) => {
    const left = await saveRest(u);
    if (left.note || left.image || left.practice || left.options.length) { put({ unsaved: left }); return; }
    setD(EMPTY);
    void nav.pop();
  };

  const send = async () => {
    if (busy || !ready || !time || !kind) return;
    setBusy(true); setProblem(null);
    try {
      const r = await ask({
        locale: lang, topicsId, questionText: d.text.trim(), options: builtOptions(d, { yes: t('aq2_true'), no: t('aq2_false') }), timeId: time.id, typeId: kind.id,
        languageControl: toOnline(ready.language), ageControl: toOnline(ready.age), genderControl: toOnline(ready.gender), countryControl: toOnline(ready.country),
      });
      const id = r?.body?.questions_details?.questions_id;
      if (!r) setProblem(t('aq2_signed_out'));
      else if (r.body?.status === 'ContentSubmission.exists') setProblem(t('aq2_exists'));
      else if (r.body?.response?.verified === false) setProblem(refused(Array.isArray(r.body.response.violated) ? r.body.response.violated : [], r.body.response.suggested ? String(r.body.response.suggested) : undefined));
      else if (!r.ok || !id) setProblem(t({ blocked: 'nt_blocked', busy: 'aq2_busy', failed: 'aq2_failed' }[notSaved('question', r.code, r.body)]));
      else {
        const ids = (r.body.options_id_details ?? {}) as Record<string, string>;
        questionAdded(topicsId, { id: String(id), text: d.text.trim(), type: kind.name, seconds: time.seconds, image: d.image || null });
        await settle({ id: String(id), note: true, image: !!d.image, practice: d.practice, options: optionPictures(d).flatMap((o) => (ids[o.n] ? [{ id: ids[o.n], image: o.image }] : [])) });
      }
    } catch { setProblem(t('aq2_failed')); }
    setBusy(false);
  };
  const again = async () => {
    if (busy || !d.unsaved) return;
    setBusy(true);
    try { await settle(d.unsaved); } catch { /* still offered on this page */ }
    setBusy(false);
  };

  const setChoice = (i: number, patch: Partial<Choice>) => change((p) => ({ ...p, choices: p.choices.map((c, j) => (j === i ? { ...c, ...patch } : c)) }));
  const chip = { root: form.chipsRoot, group: form.chips, chip: form.chip, chipSelected: form.chipOn };
  const reverse = d.type === 'reverse';
  const missing = answersProblem(d), whyMissing = whyProblem(d);
  const field = authFieldClasses('default');
  const answer = !d.type || missing ? '' : listed(d.type) ? d.choices.filter((c) => c.text.trim() && c.right).map((c) => c.text.trim()).join(', ')
    : d.type === 'true_false' ? t(d.tf ? 'aq2_true' : 'aq2_false') : d.type === 'slider' ? `${d.slider.value} ${d.slider.unit}`.trim() : d.gap.trim();

  const answers = !d.type ? (
    <p className={form.quiet}>{t('aq2_need_type')}</p>
  ) : listed(d.type) ? (
    <div className={form.section}>
      <ul className={form.choices}>
        {d.choices.map((c, i) => (
          <li key={i}>
            <TextInput id={`aq2-opt-${i}`} name={`aq2-opt-${i}`} value={c.text} onChange={(v) => setChoice(i, { text: v })} maxLength={CAPS.answer} hint={t('aq2_option_n', { n: String(i + 1) })} aria-label={t('aq2_option_n', { n: String(i + 1) })}
              prefix={<PictureButton value={c.image} onChange={(url) => setChoice(i, { image: url })} onBusy={(by) => setSaving((n) => n + by)} label={t('aq2_option_n', { n: String(i + 1) })} />}
              suffix={
                <button type="button" className={`${form.mark} ${c.right ? (reverse ? form.markWrong : form.markRight) : ''}`} aria-pressed={c.right} aria-label={`${t('aq2_option_n', { n: String(i + 1) })}: ${t(reverse ? 'aq2_is_wrong' : 'aq2_is_right')}`}
                  onMouseDown={keepFocus} onClick={() => change((p) => ({ ...p, choices: markRight(p, i) }))}>{reverse ? <CloseIcon size={20} aria-hidden="true" /> : <CheckIcon size={20} aria-hidden="true" />}</button>
              }
              helperText={c.text.length > CAPS.answer - 15 ? t('cap_room', { n: String(CAPS.answer - c.text.length) }) : undefined} classNames={field} />
            {d.choices.length > 4 && <button type="button" className={form.remove} aria-label={`${t('aq2_option_n', { n: String(i + 1) })}: ${t('aq2_remove_option')}`} onMouseDown={keepFocus} onClick={() => put({ choices: d.choices.filter((_, j) => j !== i) })}><CloseIcon size={18} aria-hidden="true" /></button>}
          </li>
        ))}
      </ul>
      {d.choices.length < 6 && <button type="button" className={form.add} onMouseDown={keepFocus} onClick={() => put({ choices: [...d.choices, { text: '', right: false, image: '' }] })}><AddIcon size={20} aria-hidden="true" />{t('aq2_add_option')}</button>}
    </div>
  ) : d.type === 'true_false' ? (
    <div className={form.two} role="radiogroup" aria-label={t('aq2_tf_which')}>
      {([true, false] as const).map((v) => (
        <button key={String(v)} type="button" role="radio" aria-checked={d.tf === v} className={form.big} onClick={() => put({ tf: v })}>
          <span className={v ? form.yes : form.no}>{v ? <CheckIcon size={34} aria-hidden="true" /> : <CloseIcon size={34} aria-hidden="true" />}</span>{t(v ? 'aq2_true' : 'aq2_false')}
        </button>
      ))}
    </div>
  ) : d.type === 'slider' ? (
    <div className={form.grid}>
      {(['min', 'max', 'value', 'unit'] as const).map((k) => (
        <TextInput key={k} id={`aq2-${k}`} name={`aq2-${k}`} label={t(`aq2_${k}`)} hint={t(`aq3_eg_${k}`)} value={d.slider[k]} onChange={(v) => change((p) => ({ ...p, slider: { ...p.slider, [k]: k === 'unit' ? v : v.replace(',', '.').replace(/[^0-9.-]/g, '') } }))}
          maxLength={12} inputMode={k === 'unit' ? 'text' : 'decimal'} classNames={field} />
      ))}
    </div>
  ) : (
    <TextInput id="aq2-gap" name="aq2-gap" label={t('aq2_gap')} hint={t('aq2_gap_hint')} value={d.gap} onChange={(v) => put({ gap: v })} maxLength={60} classNames={field} />
  );

  const steps: Step[] = [
    { id: 'ask', name: t('aq2_question'), title: t('aq3_q_ask'), note: ready ? t('aq2_in_topic', { topic: ready.topic }) : undefined, ready: d.text.trim().length > 0 && d.text.trim().length <= CAPS.question, problem: t(d.text.trim() ? 'cap_question' : 'aq2_need_text'), summary: d.text.trim(),
      body: <div className={form.section}>
        <textarea className={form.textarea} value={d.text} onChange={(e) => put({ text: e.target.value })} rows={4} maxLength={CAPS.question} placeholder={t('aq2_question_hint')} aria-label={t('aq2_question')} />
        <Room used={d.text.length} of={CAPS.question} />
        <section className={form.ideas} aria-live="polite">
          <button type="button" className={form.think} onClick={() => void think()} disabled={thinking} aria-busy={thinking}>
            <span className={form.thinkIcon}><TipIcon size={22} aria-hidden="true" /></span>
            <span className={form.words}><b>{t(thinking ? 'aq2_drafting' : ideas ? 'aq2_draft_again' : 'aq2_draft_title')}</b><span>{ideaNote ?? t('aq2_draft_body')}</span></span>
          </button>
          {ideas && (
            <ul className={form.ideaList}>
              {ideas.map((i, n) => (
                <li key={n}><button type="button" onClick={() => takeIdea(i)}><b>{i.question}</b><span>{t('aq2_draft_answer', { answer: i.options.find((o) => o.correct)?.text ?? '' })}</span></button></li>
              ))}
            </ul>
          )}
        </section>
      </div> },
    { id: 'picture', name: t('ads_s_picture'), title: t('aq3_q_picture'), note: t('aq3_n_picture'), ready: saving === 0, problem: t('pic_saving'), summary: t(d.image ? 'ads_picture_added' : 'ads_no_image'),
      body: <PicturePicker value={d.image || null} onChange={(url) => put({ image: url ?? '' })} onBusy={onMainBusy} label={t('pic_add')} note={t('pic_add_note')} /> },
    { id: 'kind', name: t('aq3_s_kind'), title: t('aq3_q_kind'), ready: !!kind, problem: t('aq2_need_type'), summary: kind?.name ?? '',
      body: <ChoiceTiles<QuestionType> label={t('aq3_q_kind')} value={d.type} onPick={(x) => change((p) => ({ ...withType(p, x), at: p.type ? p.at : p.at + 1 }))}
        options={(ready?.types ?? []).map((x) => ({ value: x.type, label: x.name, picture: <TypePicture type={x.type} /> }))} /> },
    { id: 'answers', name: t('aq3_s_answers'), title: t(d.type && !listed(d.type) ? 'aq3_q_answer' : 'aq3_q_answers'), note: d.type && listed(d.type) ? t(`aq3_n_${d.type}`) : undefined, ready: !missing, problem: missing ? t(missing) : undefined, summary: answer, body: answers },
    { id: 'why', name: t('aq3_s_why'), title: t('aq3_q_why'), note: t('aq3_n_why'), ready: !whyMissing, problem: whyMissing ? t(whyMissing) : undefined, summary: d.source.trim(),
      body: <div className={form.section}>
        <textarea className={form.textarea} value={d.why} onChange={(e) => put({ why: e.target.value })} rows={3} maxLength={CAPS.why} placeholder={t('aq3_eg_why')} aria-label={t('aq2_explanation')} />
        <Room used={d.why.length} of={CAPS.why} />
        <TextInput id="aq2-source" name="aq2-source" label={t('aq2_source')} hint={t('aq2_source_hint')} value={d.source} onChange={(v) => put({ source: v })} maxLength={300} helperText={d.hint ? t('aq2_source_check', { hint: d.hint }) : undefined} classNames={field} />
        {d.ai && (
          <label className={form.switchRow}>
            <span className={form.words}><b>{t('aq2_checked')}</b><span>{t('aq2_checked_body')}</span></span>
            <input type="checkbox" role="switch" className={form.switch} checked={d.checked} onChange={(e) => put({ checked: e.target.checked })} />
          </label>
        )}
      </div> },
    { id: 'use', name: t('aq2_time'), title: t('aq3_q_time'), optional: true, ready: !!time, problem: t('aq2_need_time'), summary: `${time ? t('cf_seconds', { n: String(time.seconds) }) : ''}${d.practice ? `, ${t('aq2_practice').toLowerCase()}` : ''}`,
      body: <div className={form.section}>
        <ChoiceChips<string> options={(ready?.times ?? []).map((x) => ({ value: x.id, label: t('cf_seconds', { n: String(x.seconds) }) }))} value={time?.id ?? null} onChange={(v) => put({ time: v })} classNames={chip} aria-label={t('aq2_time')} />
        <label className={form.switchRow}>
          <span className={form.words}><b>{t('aq2_practice')}</b><span>{t('aq2_practice_body')}</span></span>
          <input type="checkbox" role="switch" className={form.switch} checked={d.practice} onChange={(e) => put({ practice: e.target.checked })} />
        </label>
      </div> },
  ];
  const LAST = steps.length;

  const filled = d.choices.filter((c) => c.text.trim());
  const preview = (
    <div className={form.preview}>
      <p className={form.previewTop}><span>{ready?.topic}</span>{time && <span>{t('cf_seconds', { n: String(time.seconds) })}</span>}</p>
      <p className={form.previewAsk}>{d.text.trim() || t('aq3_preview_ask')}</p>
      {d.image && <img className={form.previewPicture} src={d.image} alt="" />}
      {listed(d.type) && filled.length > 0 && (
        <ul className={form.previewList}>
          {filled.map((c, i) => <li key={i} className={c.right ? (reverse ? form.previewWrong : form.previewRight) : undefined}><i>{String.fromCharCode(65 + i)}</i>{c.image && <img src={c.image} alt="" />}<span>{c.text.trim()}</span></li>)}
        </ul>
      )}
      {d.type && !listed(d.type) && answer && <ul className={form.previewList}><li className={form.previewRight}><i><CheckIcon size={16} aria-hidden="true" /></i><span>{answer}</span></li></ul>}
    </div>
  );

  // From the last look, Back goes to the last screen on the way, not to the one that was passed by.
  const back = useStepBack(d.unsaved || d.at === 0 ? null : d.at, () => {
    if (d.unsaved || d.at === 0) { void nav.pop(); return; }
    put({ at: steps[d.at]?.optional ? LAST : d.at >= LAST ? steps.map((s) => !s.optional).lastIndexOf(true) : d.at - 1 });
  });
  return (
    <Scaffold appBar={<Header title={t('aq2_title')} theme={theme} onBack={back} position="static" />}>
      {d.unsaved ? (
        <div className={form.half} role="status">
          <CheckCircleIcon size={56} aria-hidden="true" />
          <h2>{t('aq3_sent')}</h2>
          <p>{t('aq3_half')}</p>
          <button type="button" className={form.primary} onClick={() => void again()} disabled={busy} aria-busy={busy}>{t('try_again')}</button>
          <button type="button" className={form.plain} onClick={() => { setD(EMPTY); void nav.pop(); }} disabled={busy}>{t('aq3_leave')}</button>
        </div>
      ) : setup === 'failed' ? (
        <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={form.plain} onClick={load}>{t('try_again')}</button></div>
      ) : !ready ? (
        <div className={styles.page}><div className={styles.skeleton} aria-hidden="true" /></div>
      ) : (
        <Steps steps={steps} at={Math.min(d.at, LAST)} onAt={(at) => put({ at })} preview={preview} lastTitle={t('aq3_l_title')} lastNote={t('aq2_audience')} error={problem}
          finish={{ label: t('aq2_send'), run: () => void send() }} finishing={busy} blocked={saving > 0}>
          <p className={form.translated}>{t('aq3_translated')}</p>
        </Steps>
      )}
    </Scaffold>
  );
}
