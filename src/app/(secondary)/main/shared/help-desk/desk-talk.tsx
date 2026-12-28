'use client';

import { useState } from 'react';
import { CopyButton } from '../../payment-stack/payment-ui/payment-ui';
import TalkView from '@/components/Help/TalkView';
import { useLanguage } from '@/context/LanguageContext';
import { helpWords, paymentWords } from '@/lib/help/help-rules';
import { useAccount, useTalk, useTeam } from '@/lib/stacks/help-stack';
import { momentWords } from '@/utils/moment-words';
import styles from '@/components/Help/Help.module.css';

/**
 * An agent's side of a talk: who it is, their account (only once taken; the server writes down each look), and take, pass on, settle.
 * Nothing here moves money.
 */
export default function DeskTalk({ id, usersId }: { id: string; usersId: string }) {
  const { t, lang } = useLanguage();
  const h = useTalk(id, true), { talk } = h, account = useAccount(id), team = useTeam();
  const [note, setNote] = useState(false), [open, setOpen] = useState<'account' | 'pass' | null>(null), [problem, setProblem] = useState<string | null>(null), [busy, setBusy] = useState(false);
  const act = async (go: () => Promise<string>) => { setBusy(true); setProblem(null); const s = await go(); setBusy(false); if (s !== 'Tell.ok') setProblem(t(helpWords(s))); return s === 'Tell.ok'; };
  const mine = !!talk?.agent?.me, held = !!talk?.agent && !mine, a = account.data, name = (x: Record<string, string> | null) => x?.[lang] ?? x?.en ?? '';
  const fact = (k: string, v: string | number | null | undefined) => (v || v === 0) && <div><dt>{t(k)}</dt><dd>{v}</dd></div>;
  const mail = talk?.email && `mailto:${talk.email}?subject=${encodeURIComponent(`Academix #${talk.no}`)}&body=${encodeURIComponent(`\n\n> ${(talk.lines[0]?.body ?? '').replace(/\n/g, '\n> ')}`)}`;
  const strip = talk && (
    <div className={styles.strip}>
      <div className={styles.line}>
        <b>{talk.from ? `${talk.from.name} · @${talk.from.username}` : t('hd_visitor')}</b>
        <span className={styles.state} data-on={mine}>{mine ? t('hd_yours') : held ? t('hd_with', { name: talk.agent!.name }) : t('hd_free')}</span>
      </div>
      <div className={styles.line}>
        {!mine && <button type="button" className={styles.quiet} disabled={busy} onClick={() => void act(() => h.take(true))}>{t('hd_take')}</button>}
        {mine && <button type="button" className={styles.quiet} disabled={busy} onClick={() => void act(() => h.take(false))}>{t('hd_give')}</button>}
        {mine && talk.from && <button type="button" className={styles.quiet} aria-pressed={open === 'account'} onClick={() => { if (open !== 'account') account.look(); setOpen(open === 'account' ? null : 'account'); }}>{t('hd_account')}</button>}
        {mine && <button type="button" className={styles.quiet} aria-pressed={open === 'pass'} onClick={() => setOpen(open === 'pass' ? null : 'pass')}>{t('hd_pass')}</button>}
        {talk.state !== 'done' && !held && <button type="button" className={styles.quiet} disabled={busy} onClick={() => void act(h.settle)}>{t('hd_settle')}</button>}
      </div>
      {open === 'pass' && <div className={styles.line}>{(team.items ?? []).filter((x) => !x.me).map((x) => <button key={x.id} type="button" className={styles.quiet} disabled={busy} onClick={() => void act(() => h.take(true, x.id)).then((ok) => ok && setOpen(null))}>{x.name}</button>)}{team.items?.filter((x) => !x.me).length === 0 && <span>{t('hd_alone')}</span>}</div>}
      {open === 'account' && <div className={styles.scroll}>{!a ? <p className={account.failed ? styles.problem : styles.none}>{account.failed ? t('cf_load_failed') : ''}</p> : <>
        <dl className={styles.facts}>
          {fact('hd_country', name(a.country))}{fact('hd_role', name(a.role))}{fact('hd_joined', a.joined && new Date(a.joined).toLocaleDateString(lang, { day: 'numeric', month: 'short', year: 'numeric' }))}{fact('hd_email', a.email)}{fact('hd_phone', a.phone)}{fact('hd_told', a.told)}{fact('hd_balance', a.balance?.toLocaleString(lang))}
        </dl>
        <h3 className={styles.topic} style={{ padding: '14px 0 4px' }}>{t('hd_payments')}</h3>
        {a.payments.length ? <ul className={styles.rows}>{a.payments.map((p) => { const x = paymentWords(p); return <li key={p.id} className={styles.agent} style={{ padding: '8px 0' }}><div><b>{t(x.name)}, {p.coins.toLocaleString(lang)}</b><small>{t(x.state)} · {momentWords(p.at, lang)} · {p.reference}</small></div><CopyButton value={p.reference} /></li>; })}</ul> : <p>{t('hd_no_payments')}</p>}
      </>}</div>}
      <small style={{ color: 'var(--muted)', overflowWrap: 'anywhere' }}>#{talk.no}{talk.place && ` · ${talk.place}`}{talk.device && ` · ${talk.device}`} · {talk.locale?.toUpperCase()}</small>
      {problem && <p className={styles.problem} role="alert">{problem}</p>}
    </div>
  );
  return (
    <TalkView key={id} talk={h} agent usersId={usersId} strip={strip} note={note}
      boxTools={<button type="button" className={styles.quiet} aria-pressed={note} onClick={() => setNote(!note)}>{t('hd_note')}</button>}
      closed={held && !note ? <div className={styles.line}><span style={{ flex: 1 }}>{t('hd_with', { name: talk!.agent!.name })}</span><button type="button" className={styles.quiet} onClick={() => setNote(true)}>{t('hd_note_leave')}</button></div>
        : !talk?.from && !note && talk ? <div className={styles.line}>{mail ? <a className={styles.quiet} href={mail}>{t('hd_by_email', { email: talk.email! })}</a> : <span>{t('hd_no_email')}</span>}<button type="button" className={styles.quiet} onClick={() => setNote(true)}>{t('hd_note_leave')}</button></div> : undefined} />
  );
}
