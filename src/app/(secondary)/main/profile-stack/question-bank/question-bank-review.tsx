'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { TextInput } from '@academix-admin/forms';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import { useBankOverview } from './question-bank';
import styles from './question-bank.module.css';
import { keepHeld } from '@/lib/stacks/effects';

/**
 * Checking one topic of the launch bank (_bank_01), one question at a time: the keyed answer is marked; approve,
 * edit (then approve) or reject; a source is the person's, optional here. Keys: A approve, E edit, R reject. A
 * rejection in a sample turns the topic to a full check (the server decides and says so).
 */

type Option = { text: string; correct: boolean };
type Item = { id: string; subtopic: string | null; question: string; options: Option[]; explanation: string | null; difficulty: string | null };
type Queue = { mode: 'sample' | 'full' | 'approved'; items: Item[] } | 'denied' | 'failed' | null;

export default function QuestionBankReview({ topicId }: { topicId: string }) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const { state: overview, reload: reloadOverview } = useBankOverview();
  const topic = overview && typeof overview === 'object' ? overview.topics.find((x) => x.id === topicId) : undefined;
  nav.title(topic?.name || t('bk_title'));

  const key = `question-bank-queue-${topicId}`;
  const [queue, demand, setQueue] = useDemandState<Queue>(null, { key, scope: 'secondary_flow', deps: [topicId] });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('bank_review_queue', { p_topic: topicId, p_limit: 20 });
      if (error) { set(keepHeld(get())); return; }
      if (data?.status === 'Bank.not_allowed') { set('denied'); return; }
      set({ mode: data?.mode, items: (data?.items ?? []) as Item[] });
    });
  }, [demand, topicId]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', key); load(); }, [load, key]);
  useEffect(() => { if (userData) load(); }, [userData, load]);

  const q = queue && typeof queue === 'object' ? queue : null;
  const item = q?.items[0] ?? null;
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState<{ question: string; options: Option[]; explanation: string }>({ question: '', options: [], explanation: '' });
  const [source, setSource] = useState('');
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<string | null>(null);

  useEffect(() => {
    setEditing(false); setSource('');
    if (item) setDraft({ question: item.question, options: item.options.map((o) => ({ ...o })), explanation: item.explanation ?? '' });
  }, [item?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  const decide = useCallback(async (decision: 'approve' | 'fix' | 'reject') => {
    if (!item || busy || !q) return;
    setBusy(true); setNote(null);
    const { data, error } = await supabaseBrowser.rpc('bank_review_decide', {
      p_draft: item.id, p_decision: decision,
      ...(decision === 'fix' ? { p_question: draft.question, p_options: draft.options, p_explanation: draft.explanation } : {}),
      p_source: source || null,
    });
    setBusy(false);
    if (error || (data?.status !== 'Bank.ok' && data?.status !== 'Bank.not_waiting')) {
      setNote(t(data?.status === 'Bank.bad_fix' ? 'bk_bad_fix' : 'cf_load_failed'));
      return;
    }
    const rest = q.items.slice(1);
    if (data?.topic_review && data.topic_review !== q.mode) setNote(t(data.topic_review === 'full' ? 'bk_now_full' : 'bk_now_approved'));
    if (rest.length === 0 || data?.topic_review !== q.mode) { reload(); reloadOverview(); }
    else setQueue({ ...q, items: rest });
  }, [item, busy, q, draft, source, t, reload, reloadOverview, setQueue]);

  // A approve, E edit, R reject (not while typing).
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const tag = (e.target as HTMLElement)?.tagName;
      if (tag === 'INPUT' || tag === 'TEXTAREA' || e.metaKey || e.ctrlKey || editing) return;
      if (e.key === 'a') void decide('approve');
      if (e.key === 'r') void decide('reject');
      if (e.key === 'e') setEditing(true);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [decide, editing]);

  const setOption = (i: number, patch: Partial<Option>) =>
    setDraft((d) => ({ ...d, options: d.options.map((o, j) => (patch.correct ? { ...o, correct: j === i } : j === i ? { ...o, ...patch } : o)) }));

  return (
    <Scaffold appBar={<Header title={topic?.name || t('bk_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {queue === null && <div className={styles.skeleton} aria-hidden="true" />}
        {queue === 'denied' && <p className={styles.state}>{t('pc_denied')}</p>}
        {queue === 'failed' && (
          <div className={styles.state}><p>{t('cf_load_failed')}</p><button type="button" className={styles.quiet} onClick={reload}>{t('try_again')}</button></div>
        )}
        {note && <p className={styles.banner} role="status">{note}</p>}

        {q && (
          <p className={styles.sub}>
            {q.mode === 'full' ? t('bk_mode_full') : q.mode === 'approved' ? t('bk_mode_approved') : t('bk_mode_sample')}
            {topic ? ` ${t('bk_left', { n: String(topic.to_review) })}` : ''}
          </p>
        )}
        {q && !item && <p className={styles.state}>{t('bk_nothing')}</p>}

        {item && (
          <article className={styles.card} aria-busy={busy}>
            <p className={styles.meta}>{[item.subtopic, item.difficulty && t(`bk_diff_${item.difficulty}`)].filter(Boolean).join(' · ')}</p>
            {editing ? (
              <>
                <TextInput id="bq" name="bq" label={t('bk_question')} value={draft.question} onChange={(v) => setDraft((d) => ({ ...d, question: v }))} classNames={authFieldClasses('default')} />
                <div className={styles.opts} role="radiogroup" aria-label={t('bk_answers')}>
                  {draft.options.map((o, i) => (
                    <div key={i} className={styles.editOpt}>
                      <button type="button" role="radio" aria-checked={o.correct} className={o.correct ? styles.radioOn : styles.radio} onClick={() => setOption(i, { correct: true })} aria-label={t('bk_mark_right')} />
                      <TextInput id={`bo${i}`} name={`bo${i}`} value={o.text} onChange={(v) => setOption(i, { text: v })} classNames={authFieldClasses('default')} />
                    </div>
                  ))}
                </div>
                <TextInput id="be" name="be" label={t('bk_explanation')} value={draft.explanation} onChange={(v) => setDraft((d) => ({ ...d, explanation: v }))} classNames={authFieldClasses('default')} />
              </>
            ) : (
              <>
                <h2 className={styles.question}>{item.question}</h2>
                <ol className={styles.opts}>
                  {item.options.map((o, i) => (
                    <li key={i} className={o.correct ? styles.optRight : styles.opt}>
                      <span className={styles.letter}>{'ABCD'[i]}</span><span>{o.text}</span>
                      {o.correct && <span className={styles.rightTag}>{t('bk_right')}</span>}
                    </li>
                  ))}
                </ol>
                {item.explanation && <p className={styles.expl}>{item.explanation}</p>}
              </>
            )}
            <TextInput id="bs" name="bs" label={t('bk_source')} hint={t('bk_source_hint')} value={source} onChange={setSource} classNames={authFieldClasses('default')} />
            <div className={styles.actions}>
              <button type="button" className={styles.reject} onClick={() => decide('reject')} disabled={busy}>{t('bk_reject')}</button>
              {editing
                ? <button type="button" className={styles.primary} onClick={() => decide('fix')} disabled={busy}>{t('bk_save_approve')}</button>
                : <>
                    <button type="button" className={styles.quiet} onClick={() => setEditing(true)} disabled={busy}>{t('bk_edit')}</button>
                    <button type="button" className={styles.primary} onClick={() => decide('approve')} disabled={busy}>{t('bk_approve')}</button>
                  </>}
            </div>
            <p className={styles.keys}>{t('bk_keys')}</p>
          </article>
        )}
      </div>
    </Scaffold>
  );
}
