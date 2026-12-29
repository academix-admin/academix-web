'use client';

import { Fragment, useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { Avatar } from '@academix-admin/avatar';
import { CashIcon, StarIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { paymentWords, type Line } from '@/lib/help/help-rules';
import { useHelpPicture, useTalk } from '@/lib/stacks/help-stack';
import { byDay } from '@/utils/by-day';
import PageLoading from '@/components/Skeleton/PageLoading';
import WriteBox from './WriteBox';
import styles from './Help.module.css';

function Picture({ name }: { name: string }) {
  const { t } = useLanguage();
  const url = useHelpPicture(name), [big, setBig] = useState(false);
  useEffect(() => { if (!big) return; const off = (e: KeyboardEvent) => { if (e.key === 'Escape') setBig(false); }; addEventListener('keydown', off); return () => removeEventListener('keydown', off); }, [big]);
  if (!url) return <span className={styles.blank} role="img" aria-label={t('hc_a_picture')} />;
  return <><button type="button" aria-label={t('hc_open_picture')} onClick={() => setBig(true)}><img src={url} alt={t('hc_a_picture')} /></button>{big && createPortal(<button type="button" autoFocus className={styles.zoom} aria-label={t('close_text')} onClick={() => setBig(false)}><img src={url} alt="" /></button>, document.body)}</>;
}

/**
 * One talk, live, for the person or for the agent answering it (`agent`). It opens at its newest line and stays there unless the reader has
 * scrolled up. Settled, the person can give stars; writing again opens it.
 */
export default function TalkView({ talk: h, agent = false, usersId, strip, boxTools, note = false, closed }: {
  talk: ReturnType<typeof useTalk>; agent?: boolean; usersId: string; strip?: ReactNode; boxTools?: ReactNode; note?: boolean;
  /** In place of the box: why nothing can be written. */
  closed?: ReactNode;
}) {
  const { t, lang } = useLanguage();
  const { talk, status, live, older } = h, lines = talk?.lines ?? [];
  const scroller = useRef<HTMLDivElement>(null), low = useRef(true), kept = useRef<{ first?: number; height: number }>({ height: 0 });
  const newest = lines[lines.length - 1]?.id, oldest = lines[0]?.id;
  useLayoutEffect(() => {
    const el = scroller.current;
    if (!el) return;
    if (kept.current.first !== undefined && oldest !== kept.current.first && !low.current) el.scrollTop += el.scrollHeight - kept.current.height;
    else if (low.current) el.scrollTop = el.scrollHeight;
    kept.current = { first: oldest, height: el.scrollHeight };
  }, [newest, oldest, lines.length, talk?.state]);
  // The box grows, a picture arrives, the keyboard opens: at the end, it stays at the end.
  useEffect(() => {
    const el = scroller.current;
    if (!el) return;
    const see = new ResizeObserver(() => { if (low.current) el.scrollTop = el.scrollHeight; });
    see.observe(el); if (el.firstElementChild) see.observe(el.firstElementChild);
    return () => see.disconnect();
  }, [status]);
  // The box floats: the talk ends as far up as the box is tall.
  const box = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    const fit = () => { el.parentElement?.style.setProperty('--box', `${el.offsetHeight}px`); const talked = scroller.current; if (talked && low.current) talked.scrollTop = talked.scrollHeight; }, see = new ResizeObserver(fit);
    fit(); see.observe(el);
    return () => see.disconnect();
  }, [status]);
  if (!talk) return status === 'loading' ? <div className={styles.page}><PageLoading card rows={3} onRetry={h.reload} /></div>
    : <div className={styles.none}><p>{t(status === 'gone' ? 'hc_gone' : 'cf_load_failed')}</p>{status !== 'gone' && <button type="button" className={styles.quiet} onClick={h.reload}>{t('try_again')}</button>}</div>;
  const mine = (l: Line) => l.team === agent, pay = talk.payment && paymentWords(talk.payment);
  const send = async (body: string, picture: string | null) => { low.current = true; void h.send(body, picture, { note }); return null; };
  return (
    <div className={styles.talk}>
      {strip}
      {!live && <p className={styles.paused} role="status">{t('hc_paused')}</p>}
      <div ref={scroller} className={styles.lines} onScroll={(e) => { const el = e.currentTarget; low.current = el.scrollHeight - el.scrollTop - el.clientHeight < 60; }}>
        <div className={styles.linesIn} role="log" aria-label={t('hc_messages')}>
          <div className={styles.start}>
            {talk.more ? <button type="button" className={styles.quiet} disabled={older} onClick={() => void h.loadOlder()}>{t('hc_older')}</button> : <span>{t(`hc_${talk.kind}`)} · #{talk.no}</span>}
            {pay && talk.payment && !talk.more && <p className={styles.about}><CashIcon size={22} /><span>{t(pay.name)}, {talk.payment.coins.toLocaleString(lang)} · {t(pay.state)}<small>{talk.payment.reference}</small></span></p>}
          </div>
          {byDay(lines, (l) => l.at, lang).map((d) => (
            <Fragment key={d.day}>
              <span className={styles.day}>{d.name}</span>
              {d.list.map((l, i) => {
                const side = mine(l) ? 'me' : 'them', next = d.list[i + 1], last = !next || mine(next) !== mine(l) || !!next.note !== !!l.note || next.name !== l.name || new Date(next.at).getTime() - new Date(l.at).getTime() > 300_000, before = d.list[i - 1];
                return (
                  <Fragment key={l.id}>
                    <div className={styles.bubble} data-side={side} data-note={l.note} data-joined={!!before && mine(before) === mine(l)}>
                      {side === 'them' && <span className={styles.face}>{last && <Avatar src={agent ? talk.from?.image : l.image} name={agent ? talk.from?.name ?? t('hd_visitor') : l.name} size={28} alt="" />}</span>}
                      <div className={styles.said} data-picture={l.picture && !l.body ? 'only' : undefined}>{l.picture && <Picture name={l.picture} />}{l.body && <span>{l.body}</span>}</div>
                    </div>
                    {l.going === 'failed' ? <p className={styles.when} data-side="me"><button type="button" onClick={() => void h.again(l)}>{t('hc_not_sent')}</button></p>
                      : l.going === 'sending' ? <p className={styles.when} data-side="me">{t('ra_sending')}</p>
                      : last && <p className={styles.when} data-side={side}>{l.note ? `${t('hd_note')} · ` : ''}{side === 'them' ? `${(agent ? talk.from?.name : l.name) ?? t('hd_visitor')} · ` : agent && l.name ? `${l.name} · ` : ''}{new Date(l.at).toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' })}</p>}
                  </Fragment>
                );
              })}
            </Fragment>
          ))}
          {!agent && talk.state === 'open' && !lines.some((l) => l.team) && <p className={styles.start}>{t('hc_got_it')}</p>}
        </div>
      </div>
      <div ref={box} className={styles.box}><div className={styles.boxIn}>
        {!agent && talk.state === 'asked' && <div className={`${styles.line} ${styles.floats}`}><span style={{ flex: 1, fontWeight: 700 }}>{t('hc_is_sorted')}</span><button type="button" className={styles.quiet} onClick={() => void h.settle()}>{t('hc_yes_sorted')}</button></div>}
        {!agent && talk.state === 'done' && <div className={`${styles.settled} ${styles.floats}`}>
          <span>{t(talk.stars ? 'hc_thanks' : 'hc_rate')}</span>
          <div className={styles.stars} role="group" aria-label={t('hc_rate')}>{[1, 2, 3, 4, 5].map((n) => <button key={n} type="button" aria-label={t('hc_star_n', { n })} aria-pressed={n <= (talk.stars ?? 0)} onClick={() => void h.rate(n)}><StarIcon size={32} /></button>)}</div>
        </div>}
        {closed ? <div className={styles.floats}>{closed}</div> : <WriteBox small label={t(note ? 'hd_note' : agent ? 'hd_answer' : 'hc_reply')} hint={t(note ? 'hd_note_hint' : agent ? 'hd_answer' : talk.state === 'done' ? 'hc_again' : 'hc_reply')} usersId={usersId} note={note} tools={boxTools} onSend={send} />}
      </div></div>
    </div>
  );
}
