'use client';

import { useCallback, useRef, useState } from 'react';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import { TextInput } from '@academix-admin/forms';
import { Header } from '@academix-admin/header';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import DateWheel from '@/components/DateWheel/DateWheel';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import DialogCancel from '@/components/DialogCancel';
import Steps, { ChoiceTiles, type Step } from '@/components/Steps/Steps';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { ensureSession } from '@/utils/checkers';
import { PictureCard } from '../pay-flow/pay-card';
import { Check } from '../payment-ui/payment-ui';
import { MOST_DAYS, dayOf, daysIn, daysOf, isEmail, sayDay, sayDays, ymd, type Period } from './statement-days';
import styles from './statements-page.module.css';
import { useStepBack } from '@/hooks/useStepBack';

const URL = 'https://vsso71jg7d.execute-api.eu-north-1.amazonaws.com/prod/statements/request';
const PERIODS: [Period, string][] = [['month', 'sm_month'], ['last', 'sm_last_month'], ['m3', 'st_p_90d'], ['m6', 'st_p_180d'], ['m12', 'st_p_365d'], ['own', 'st_p_custom']];
type Draft = { at: number; period: Period | null; from?: string; to?: string; format: 'pdf' | 'csv'; other: boolean; email: string };
const START: Draft = { at: 0, period: null, format: 'pdf', other: false, email: '' };

const Mail = () => <span className={styles.mark} aria-hidden="true"><svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor"><path d="M4 5h16a2 2 0 0 1 2 1.7l-10 5.8L2 6.7A2 2 0 0 1 4 5Zm-2 4 9.5 5.5a1 1 0 0 0 1 0L22 9v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V9Z" /></svg></span>;
const Day = () => <span className={styles.mark} aria-hidden="true"><svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor"><path d="M7 2a1 1 0 0 1 1 1v1h8V3a1 1 0 1 1 2 0v1h1a2 2 0 0 1 2 2v3H3V6a2 2 0 0 1 2-2h1V3a1 1 0 0 1 1-1ZM3 11h18v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-8Z" /></svg></span>;
/** The file itself, small: a sheet of paper, or a grid. */
const File = ({ kind }: { kind: 'pdf' | 'csv' }) => <span className={styles.file} data-kind={kind}><span>{Array.from({ length: kind === 'pdf' ? 5 : 12 }, (_, i) => <i key={i} />)}</span></span>;

/**
 * A statement (owner, 27 Dec 2026), one question a screen: which days. How it comes (PDF) and where to (their own email) are answered already
 * and open from the last look; then it is sent, and the page says where it went. academix-app's statements_payment_screen.dart is its twin.
 */
export default function StatementsPage() {
  const { theme } = useTheme(), { t, lang } = useLanguage(), nav = useNav();
  nav.title(t('page_title_statements'));
  const { userData } = useUserData(), mine = userData?.usersEmail ?? '';
  const [scope] = useState(() => `statement:${nav.id}:${nav.peek()?.uid ?? ''}`);
  const [d, , setD] = useDemandState<Draft>(START, { key: 'draft', scope });
  const [problem, setProblem] = useState<string | null>(null), [sending, setSending] = useState(false);
  const [sent, setSent] = useState<{ to: string; count: number | null } | null>(null);
  const [which, setWhich] = useState<'from' | 'to'>('from');
  const [sheetId, sheet, sheetOpen] = useBottomController();
  const put = useCallback((patch: Partial<Draft>) => { setD((was) => ({ ...was, ...patch })); setProblem(null); }, [setD]);
  usePageLifecycle(nav, { onExit: (c: { stack: { uid: string }[]; previous?: { uid: string } }) => { if (!c.stack.some((e) => e.uid === c.previous?.uid)) StateStack.core.clearScope(scope); } }, [scope]);

  const days = daysOf(d.period, d), other = d.other || !mine, to = (other ? d.email : mine).trim(), good = isEmail(to);
  const long = d.period === 'own' && d.from && d.to && d.from <= d.to && daysIn({ from: d.from, to: d.to }) > MOST_DAYS;

  const busy = useRef(false);
  const send = async () => {
    if (busy.current || !days || !good) return;
    busy.current = true; setSending(true); setProblem(null);
    try {
      const jwt = await ensureSession();
      if (!jwt) throw new Error('no session');
      const r = await fetch(URL, {
        method: 'POST', headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' }, signal: AbortSignal.timeout(45_000),
        body: JSON.stringify({ locale: lang, email: to, fromDate: days.from, toDate: days.to, format: d.format, minutesAhead: -new Date().getTimezoneOffset() }),
      });
      const a = await r.json().catch(() => ({}));
      if (r.status === 429) return setProblem(t('sm_enough'));
      if (!r.ok || a.status !== 'success') throw new Error(`${r.status} ${a.error ?? a.message ?? ''}`);
      setSent({ to, count: typeof a.count === 'number' ? a.count : null });
    } catch (e) { console.error('[statement]', e); setProblem(t('sm_failed')); }
    finally { busy.current = false; setSending(false); }
  };

  const pick = (end: 'from' | 'to') => { setWhich(end); if (!d[end]) put({ [end]: ymd(new Date()) }); sheet.open(); };
  const steps: Step[] = [{
    id: 'days', name: t('sm_days'), title: t('sm_which'), ready: !!days, summary: days ? sayDays(days, lang) : '',
    problem: t(d.period !== 'own' ? 'sm_days_need' : long ? 'sm_long' : d.from && d.to ? 'sm_order' : 'sm_both'),
    body: <ul className={styles.picks} role="radiogroup" aria-label={t('sm_which')}>{PERIODS.map(([p, word]) => { const on = d.period === p, x = p === 'own' ? null : daysOf(p, {}); return (
      <li key={p}><button type="button" role="radio" aria-checked={on} onClick={() => put({ period: p })}><Day /><span><b>{t(word)}</b>{x && <small>{sayDays(x, lang)}</small>}</span>{on && <Check />}</button>
        {on && p === 'own' && <div className={styles.ends}>{(['from', 'to'] as const).map((end) => <button key={end} type="button" onClick={() => pick(end)}><small>{t(end === 'from' ? 'sm_first' : 'sm_last')}</small><b data-empty={!d[end]}>{d[end] ? sayDay(d[end]!, lang) : t('select_text')}</b></button>)}</div>}
      </li>); })}</ul>,
  }, {
    id: 'file', name: t('sm_file'), title: t('sm_how'), ready: true, optional: true, summary: d.format === 'pdf' ? 'PDF' : t('sm_sheet'),
    body: <ChoiceTiles label={t('sm_how')} value={d.format} onPick={(format) => put({ format })} options={[
      { value: 'pdf', label: 'PDF', note: t('sm_pdf_note'), picture: <File kind="pdf" /> }, { value: 'csv', label: t('sm_sheet'), note: t('sm_sheet_note'), picture: <File kind="csv" /> }]} />,
  }, {
    id: 'to', name: t('sm_to'), title: t('sm_where'), ready: good, optional: !!mine, problem: t('sm_bad_email'), summary: to,
    body: <>
      {mine && <ul className={styles.picks} role="radiogroup" aria-label={t('sm_where')}>{[false, true].map((o) => <li key={String(o)}><button type="button" role="radio" aria-checked={d.other === o} onClick={() => put({ other: o })}><Mail /><span><b>{o ? t('sm_other') : t('sm_mine')}</b><small>{o ? t('sm_other_note') : mine}</small></span>{d.other === o && <Check />}</button></li>)}</ul>}
      {other && <TextInput id="statement-email" name="statement-email" type="email" inputMode="email" autoComplete="email" aria-label={t('email_placeholder')} hint="name@example.com" value={d.email} onChange={(v) => put({ email: v })} classNames={{ root: styles.boxRoot, input: styles.boxInput }} />}
    </>,
  }];

  const at = Math.min(d.at, steps.length), paper = (
    <PictureCard live><div className={styles.paper}>
      <span className={styles.kind}>{d.format === 'pdf' ? 'PDF' : t('sm_sheet')}</span>
      <b>{userData?.usersNames || t('statements_text')}</b><small>{days ? sayDays(days, lang) : t('sm_days_wait')}</small>
      {d.format === 'pdf' ? <span className={styles.lines} aria-hidden="true">{[0, 1, 2].map((i) => <i key={i} />)}</span> : <span className={styles.cells} aria-hidden="true">{Array.from({ length: 12 }, (_, i) => <i key={i} />)}</span>}
    </div></PictureCard>
  );
  const back = useStepBack(sent || at === 0 ? null : at, () => { if (sent || at === 0) { void nav.pop(); return; } if (!sending) put({ at: 0 }); });
  return (
    <Scaffold appBar={<Header title={t('statements_text')} theme={theme} onBack={back} position="static" />}>
      {sent ? (
        <div className={styles.sent} role="status">
          <h2>{t('sm_sent')}</h2><p>{t(sent.count === 0 ? 'sm_sent_empty' : 'sm_sent_note', { email: sent.to })}</p>
          {paper}<FloatingActionSpacer /><FloatingAction label={t('steps_done')} onClick={() => void nav.pop()} align="center" wide />
        </div>
      ) : (
        <Steps steps={steps} at={at} onAt={(i) => put({ at: i })} preview={paper} lastTitle={t('sm_ready')} lastNote={t('sm_ready_note')} error={problem} finish={{ label: t('st_send'), run: () => void send() }} finishing={sending} />
      )}
      <BottomViewer historyRoute="statement-day" id={sheetId} isOpen={sheetOpen} onClose={sheet.close} ariaLabel={t(which === 'from' ? 'sm_first' : 'sm_last')} closeThreshold={0.2} zIndex={1000}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }} layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '520px' }}>
        <div className={styles.sheet}>
          <h2>{t(which === 'from' ? 'sm_first' : 'sm_last')}</h2>
          <DateWheel key={which} onChange={(x: Date) => put({ [which]: ymd(x) })} quickDate={false} opacity={0.5} itemExtent={36} useMagnifier magnification={1.3} textSize={18} height={180}
            startFromDate={dayOf(d[which] ?? ymd(new Date()))} maxDate={new Date()} backgroundColor="var(--bg)" primaryTextColor="var(--ink)" secondaryTextColor="var(--muted)" todayText={t('today_text')} yesterdayText={t('yesterday_text')} />
          <button type="button" className={styles.done} onClick={() => { if (!d[which]) put({ [which]: ymd(new Date()) }); sheet.close(); }}>{t('steps_done')}</button>
        </div>
      </BottomViewer>
    </Scaffold>
  );
}
