'use client';

import { useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { CheckCircleIcon, ClockIcon, WarningIcon } from '@/components/Icons/Icons';
import FeedScene from '@/components/FeedScene/FeedScene';
import { topicScene } from '@/lib/feed/topic-scene';
import flow from '../creator-flow.module.css';
import styles from './earnings-work.module.css';

/** The two halves under Contribute's picture (_earn_01): how your questions are doing, and what they, prizes and invites paid. */
type Source = 'questions' | 'prizes' | 'invites';
type Weekly = { week: string } & Record<Source, number>;
/** `translations` and `translated_by_others` are parts of `by_source.questions`; `writer_share` is what a first writer keeps, in percent (_translate_01). */
export type Earnings = { translations?: number; translated_by_others?: number; writer_share?: number; total: number; month: number; by_source: Record<Source, number>; weekly: Weekly[] | null; latest: { source: Source; amount: number; at: string }[] };
export type Work = {
  made: number; checked: number; live: number; waiting: number; sent_back: number; answers: number; right_rate: number | null;
  top: { questions_id: string; text: unknown; answers: number; right_rate: number | null; made: boolean }[];
};

export const coins = (n: number, lang: string) => n.toLocaleString(lang, Number.isInteger(n) ? undefined : { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const percent = (r: number | null) => (r == null ? '–' : `${Math.round(r * 100)}%`);
export function questionText(text: unknown, lang: string): string {
  if (typeof text === 'string') return text;
  if (!text || typeof text !== 'object') return '';
  const o = text as Record<string, unknown>, v = o[lang] ?? o.en ?? o.default ?? Object.values(o)[0];
  return typeof v === 'string' ? v : '';
}
type Reading = { failed: boolean; again: () => void };
function Waiting({ failed, again }: Reading) {
  const { t } = useLanguage();
  return failed
    ? <div className={flow.state}><p>{t('cb_load_failed')}</p><button type="button" className={flow.quiet} onClick={again}>{t('try_again')}</button></div>
    : <div className={flow.skeleton} aria-hidden="true" />;
}

export function WorkPanel({ work: w, writes, checks, ...reading }: { work: Work | null; writes: boolean; checks: boolean } & Reading) {
  const { t, lang } = useLanguage();
  if (!w) return <Waiting {...reading} />;
  const states = [
    { key: 'live', n: w.live, label: t('work_live'), icon: <CheckCircleIcon size={18} /> },
    { key: 'waiting', n: w.waiting, label: t('work_waiting'), icon: <ClockIcon size={18} /> },
    { key: 'back', n: w.sent_back, label: t('work_sent_back'), icon: <WarningIcon size={18} /> },
  ];
  return (
    <section className={styles.part} aria-labelledby="work-title">
      <h2 id="work-title" className={styles.title}>{t('work_title')}</h2>
      {writes && (w.made > 0 ? (
        <>
          <div className={styles.meter} aria-hidden="true">{states.filter((s) => s.n > 0).map((s) => <i key={s.key} data-state={s.key} style={{ flexGrow: s.n }} />)}</div>
          <ul className={styles.states}>{states.map((s) => <li key={s.key} data-state={s.key}>{s.icon}<b>{s.n.toLocaleString(lang)}</b><span>{s.label}</span></li>)}</ul>
        </>
      ) : <p className={styles.note}>{t('cb_none_written')}</p>)}
      {(w.answers > 0 || checks) && (
        <dl className={styles.figures}>
          {w.answers > 0 && <><div><dt>{t('work_answered')}</dt><dd>{w.answers.toLocaleString(lang)}</dd></div><div><dt>{t('work_right')}</dt><dd>{percent(w.right_rate)}</dd></div></>}
          {checks && <div><dt>{t('work_checked')}</dt><dd>{w.checked.toLocaleString(lang)}</dd></div>}
        </dl>
      )}
      {w.top.length > 0 && (
        <>
          <h3 className={styles.sub}>{t('work_top')}</h3>
          <ol className={styles.top}>
            {w.top.map((q) => {
              const text = questionText(q.text, lang) || t('work_question');
              return (
                <li key={q.questions_id}>
                  <span className={styles.topPicture} aria-hidden="true"><FeedScene scene={topicScene(text)} still /></span>
                  <span className={styles.topWords}><b>{text}</b><span>{q.answers ? t('work_top_meta', { n: q.answers.toLocaleString(lang), right: percent(q.right_rate) }) : t('work_top_none')}{q.made ? '' : ` · ${t('work_you_checked')}`}</span></span>
                </li>
              );
            })}
          </ol>
        </>
      )}
    </section>
  );
}

export function EarningsPanel({ earnings: e, ...reading }: { earnings: Earnings | null } & Reading) {
  const { t, lang } = useLanguage();
  const [at, setAt] = useState<number | null>(null);
  if (!e) return <Waiting {...reading} />;
  const weeks = e.weekly ?? [], sum = (w: Weekly) => w.questions + w.prizes + w.invites, peak = Math.max(1, ...weeks.map(sum));
  const shown = weeks[at ?? weeks.length - 1], day = (iso: string) => new Date(iso).toLocaleDateString(lang, { day: 'numeric', month: 'short' });
  const parts = [['earn_from_translations', e.translations ?? 0], ['earn_from_translated', e.translated_by_others ?? 0]] as const;
  const sources = (['questions', 'prizes', 'invites'] as Source[]).map((k) => ({ k, n: e.by_source[k] })), most = Math.max(1, ...sources.map((s) => s.n));
  return (
    <section className={styles.part} aria-labelledby="earn-title">
      <h2 id="earn-title" className={styles.title}>{t('earn_title')}</h2>
      <dl className={styles.sources}>
        {sources.map(({ k, n }) => <div key={k}><dt>{t(`earn_src_${k}`)}</dt><dd>{coins(n, lang)}</dd><i aria-hidden="true"><b style={{ width: `${(n / most) * 100}%` }} /></i>
          {k === 'questions' && parts.map(([words, v]) => v > 0 && <dd key={words} className={styles.partOf}>{t(words, { n: coins(v, lang) })}</dd>)}</div>)}
      </dl>
      {weeks.some((w) => sum(w) > 0) && (
        <>
        <div className={styles.chartHead}><h3 className={styles.sub}>{t('earn_weeks')}</h3>{shown && <span aria-live="polite">{t('earn_week_value', { date: day(shown.week), amount: coins(sum(shown), lang) })}</span>}</div>
        <div className={styles.chart} role="group" aria-label={t('earn_weeks')} onMouseLeave={() => setAt(null)}>
          {weeks.map((w, i) => (
            <button key={w.week} type="button" data-on={i === (at ?? weeks.length - 1)} aria-label={t('earn_week_value', { date: day(w.week), amount: coins(sum(w), lang) })}
              onMouseEnter={() => setAt(i)} onFocus={() => setAt(i)} onClick={() => setAt(i)}><i style={{ height: `${Math.max(3, (sum(w) / peak) * 100)}%` }} /></button>
          ))}
        </div>
        </>
      )}
      <h3 className={styles.sub}>{t('earn_latest')}</h3>
      <ul className={styles.rows}>
        {e.latest.slice(0, 5).map((l, i) => <li key={i}><span>{t(`earn_row_${l.source}`)}</span><time dateTime={l.at}>{day(l.at)}</time><b>+{coins(l.amount, lang)}</b></li>)}
      </ul>
    </section>
  );
}
