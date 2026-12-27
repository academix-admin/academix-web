'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { questionNoteSaved, keepHeld } from '@/lib/stacks/effects';
import { CheckIcon, VerifiedIcon } from '@/components/Icons/Icons';
import flow from '../creator-flow.module.css';
import styles from './creator-question-note.module.css';

/**
 * A question's source and explanation (ACADEMIX_PLAN 5.4e rule 1), for its writer: the card players read after the quiz, filling in
 * as they type. A reviewer cannot approve a question without it. Once the question is approved what is there stays, and only what is
 * missing is asked for; the server decides (`question_get_note`, `question_set_note`). Arrives with the question's id only.
 */

type Note = { text: string; explanation: string; source: string; editable: boolean; approved: boolean };
type Draft = { why: string; source: string };

export default function CreatorQuestionNote({ questionsId }: { questionsId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('qn_title'));
  const key = `questionNote:${questionsId}`;
  const [note, demandNote] = useDemandState<Note | null | 'failed'>(null, { key, scope: 'secondary_flow', deps: [lang] });
  // What they typed and have not saved: leaving and coming back loses nothing.
  const [draft, , setDraft] = useDemandState<Draft | null>(null, { key: `question-note-draft:${questionsId}`, scope: 'secondary_flow' });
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
  // Checked already: it stays, so it is not asked for again.
  const fixedWhy = !!ready && (!ready.editable || (ready.approved && !!ready.explanation.trim())), fixedSource = !!ready && (!ready.editable || (ready.approved && !!ready.source.trim()));
  const why = (fixedWhy ? undefined : draft?.why) ?? ready?.explanation ?? '';
  const source = (fixedSource ? undefined : draft?.source) ?? ready?.source ?? '';
  const badWhy = why.trim().length < 10, badSource = source.trim().length < 4;
  const missing = badWhy ? t('aq2_need_explanation') : badSource ? t('aq2_need_source') : null;
  const put = (d: Partial<Draft>) => { setDraft({ why, source, ...d }); setMessage(null); };

  const save = async () => {
    setTried(true);
    setMessage(null);
    if (missing || saving || !ready?.editable) return;
    setSaving(true);
    let status = 'error';
    try {
      const { data, error } = await supabaseBrowser.rpc('question_set_note', { p_locale: lang, p_questions_id: questionsId, p_explanation: why.trim(), p_source: source.trim() });
      if (!error) status = String(data?.status ?? 'error');
    } catch { /* said below */ }
    setSaving(false);
    if (status === 'Note.saved' || status === 'Note.locked') {
      if (status === 'Note.saved') questionNoteSaved(questionsId, why.trim(), source.trim()); else StateStack.core.resetDemand('secondary_flow', key);
      setDraft(null);
      nav.pop();
      return;
    }
    setMessage(t(status === 'Note.not_allowed' ? 'qn_not_allowed' : 'qn_failed'));
  };

  const problem = message ?? (tried ? missing : null);
  return (
    <Scaffold appBar={<Header title={t('qn_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {note === 'failed' ? (
          <div className={flow.state}>
            <p>{t('cf_load_failed')}</p>
            <button type="button" className={flow.quiet} onClick={() => { StateStack.core.resetDemand('secondary_flow', key); load(); }}>{t('try_again')}</button>
          </div>
        ) : !ready ? (
          <><div className={styles.wait} aria-hidden="true" /><div className={styles.wait} aria-hidden="true" /></>
        ) : (
          <>
            <section className={styles.card} aria-label={t('qn_after')}>
              <p className={styles.after}><i><CheckIcon size={19} aria-hidden="true" /></i>{t('qn_after')}</p>
              <h2>{ready.text}</h2>
              <p className={`${styles.why} ${why.trim() ? '' : styles.empty}`}>{why.trim() || t('aq3_eg_why')}</p>
              <p className={styles.from}>{t('qv_source')} {source.trim().replace(/^https?:\/\//i, '') || '...'}</p>
            </section>
            {!ready.editable ? (
              <p className={styles.locked}><VerifiedIcon size={26} aria-hidden="true" />{t('qn_locked')}</p>
            ) : (
              <form className={styles.form} onSubmit={(e) => { e.preventDefault(); void save(); }}>
                {!fixedWhy && (
                  <label className={styles.field}>{t('aq3_q_why')}
                    <textarea className={styles.input} value={why} onChange={(e) => put({ why: e.target.value })} rows={3} maxLength={240} placeholder={t('aq3_eg_why')} aria-invalid={tried && badWhy} />
                  </label>
                )}
                {!fixedSource && (
                  <label className={styles.field}>{t('qn_from')}
                    <input className={styles.input} value={source} onChange={(e) => put({ source: e.target.value })} maxLength={300} placeholder={t('aq2_source_hint')} aria-invalid={tried && !badWhy && badSource} />
                  </label>
                )}
                {problem ? <p className={styles.problem} role="alert">{problem}</p> : <p className={styles.lead}>{t('qn_lead')}</p>}
                <button type="submit" hidden aria-hidden="true" tabIndex={-1} />
                <FloatingActionSpacer />
              </form>
            )}
          </>
        )}
        {ready?.editable && <FloatingAction label={t('qn_save')} onClick={() => void save()} align="center" wide loading={saving} />}
      </div>
    </Scaffold>
  );
}
