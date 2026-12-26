'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import styles from '../creator-flow.module.css';
import form from '../creator-add-question/creator-add-question.module.css';
import { questionNoteSaved, keepHeld } from '@/lib/stacks/effects';

/**
 * A question's source and explanation (ACADEMIX_PLAN 5.4e rule 1), for its writer: why the answer is
 * right and where it comes from, shown to players after the quiz. A reviewer cannot approve a question
 * without them. Once the question is approved, what is there stays (a gap can still be filled); the
 * server decides (`question_get_note`, `question_set_note`). Arrives with the question's id only.
 */

type Note = { text: string; explanation: string; source: string; editable: boolean; approved: boolean };

export default function CreatorQuestionNote({ questionsId }: { questionsId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('qn_title'));
  const key = `questionNote:${questionsId}`;
  const [note, demandNote] = useDemandState<Note | null | 'failed'>(null, { key, scope: 'secondary_flow', deps: [lang] });
  const [explanation, setExplanation] = useState<string | null>(null);
  const [source, setSource] = useState<string | null>(null);
  const [tried, setTried] = useState(false);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState<string | null>(null);

  const load = useCallback(() => {
    demandNote(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('question_get_note', { p_locale: lang, p_questions_id: questionsId });
      if (error || data?.status !== 'Note.ok') { set(keepHeld(get())); return; }
      set({ text: String(data.questions_text ?? ''), explanation: String(data.explanation ?? ''), source: String(data.source ?? ''),
        editable: data.editable !== false, approved: data.approved === true });
    });
  }, [demandNote, lang, questionsId]);
  useEffect(() => { if (userData) load(); }, [userData, load]);

  const ready = note && note !== 'failed' ? note : null;
  const expl = explanation ?? ready?.explanation ?? '';
  const src = source ?? ready?.source ?? '';
  const problem = expl.trim().length < 10 ? t('aq2_need_explanation') : src.trim().length < 4 ? t('aq2_need_source') : null;

  const save = async () => {
    setTried(true);
    setMessage(null);
    if (problem || saving || !ready?.editable) return;
    setSaving(true);
    const { data, error } = await supabaseBrowser.rpc('question_set_note', { p_locale: lang, p_questions_id: questionsId, p_explanation: expl.trim(), p_source: src.trim() });
    setSaving(false);
    const status = error ? 'error' : String(data?.status ?? '');
    if (status === 'Note.saved' || status === 'Note.locked') {
      if (status === 'Note.saved') questionNoteSaved(questionsId, expl.trim(), src.trim()); else StateStack.core.resetDemand('secondary_flow', key);
      nav.pop();
      return;
    }
    setMessage(status === 'Note.not_allowed' ? t('qn_not_allowed') : t('qn_failed'));
  };

  return (
    <Scaffold appBar={<Header title={t('qn_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {note === 'failed' ? (
          <div className={styles.state}>
            <p>{t('cf_load_failed')}</p>
            <button type="button" className={styles.quiet} onClick={() => { StateStack.core.resetDemand('secondary_flow', key); load(); }}>{t('try_again')}</button>
          </div>
        ) : !ready ? (
          <div className={styles.skeleton} aria-hidden="true" />
        ) : (
          <form className={form.form} onSubmit={(e) => { e.preventDefault(); void save(); }}>
            <div className={styles.noteLead}>
              <h1 className={styles.leadTitle}>{ready.text}</h1>
              <p className={styles.leadSub}>{ready.editable ? t('qn_lead') : t('qn_locked')}</p>
            </div>
            <label className={form.block}>
              <span className={form.label}>{t('aq2_explanation')}</span>
              <textarea className={form.textarea} value={expl} onChange={(e) => setExplanation(e.target.value)} rows={3} maxLength={240}
                placeholder={t('aq2_explanation_hint')} readOnly={!ready.editable} aria-invalid={tried && expl.trim().length < 10} />
            </label>
            <TextInput id="qn-source" name="qn-source" label={t('aq2_source')} hint={t('aq2_source_hint')} value={src} onChange={setSource}
              maxLength={300} readOnly={!ready.editable} classNames={authFieldClasses('default')} />
            {tried && problem && <p className={form.problem} role="alert">{problem}</p>}
            {message && <p className={form.problem} role="alert">{message}</p>}
            <button type="submit" hidden aria-hidden="true" tabIndex={-1} />
            <FloatingActionSpacer />
          </form>
        )}
        {ready?.editable && (
          <FloatingAction label={saving ? t('qn_saving') : t('qn_save')} onClick={() => void save()} align="center" wide loading={saving} className={form.fab} />
        )}
      </div>
    </Scaffold>
  );
}
