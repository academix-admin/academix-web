'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { LanguageMark } from '@/components/ChoiceMark/ChoiceMark';
import { ChevronRightIcon } from '@/components/Icons/Icons';
import FeedScene from '@/components/FeedScene/FeedScene';
import flow from '../creator-flow.module.css';
import SourceCard from './source-card';
import { ask } from './ask';
import { missing, type Hand, type Home, type Words } from './translation';
import styles from './translate.module.css';
import { CAPS } from '@/lib/word-caps';
import { useStepBack } from '@/hooks/useStepBack';

/**
 * Translate (owner, 27 Dec 2026): one thing at a time, from the language the translator picks into the one they signed up with. Its
 * first words on a picture, the new ones under each. It goes live only when a reviewer who reads that language approves it, so what
 * comes back says why and is fixed here. What was typed is kept until it is sent. The server picks what comes next (_translate_01).
 */
const SCOPE = 'secondary_flow';

export default function TranslatePage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('cb_translate'));
  const me = userData?.usersId ?? '', homeKey = `translate-home:${me}`, handKey = `translate-hand:${me}`;
  const [home, readHome, setHome] = useDemandState<Home | 'failed' | null>(null, { key: homeKey, scope: SCOPE, deps: [lang, me] });
  const [hand, readHand, setHand] = useDemandState<Hand | 'failed' | null>(null, { key: handKey, scope: SCOPE, deps: [me] });
  const item = hand && hand !== 'failed' ? hand.item : undefined;
  const [draft, , setDraft] = useDemandState<Words | null>(null, { key: `translate-draft:${item?.translation_id ?? ''}`, scope: SCOPE, persist: true });
  const [picking, setPicking] = useState(false);
  const back = useStepBack(picking ? 'pick' : null, () => { if (picking) setPicking(false); else void nav.pop(); });
  const [busy, setBusy] = useState<'send' | 'skip' | 'pick' | null>(null);
  const [tried, setTried] = useState(false);
  const [said, setSaid] = useState<{ bad: boolean; words: string } | null>(null);

  const load = useCallback(() => {
    readHome(async ({ get, set }) => { set((await ask<Home>('translate_home', { p_locale: lang })) ?? get() ?? 'failed'); });
    readHand(async ({ get, set }) => { set((await ask<Hand>('translate_next')) ?? get() ?? 'failed'); });
  }, [readHome, readHand, lang]);
  useEffect(() => { if (me) load(); }, [me, load]);
  const again = () => { StateStack.core.resetDemand(SCOPE, homeKey); StateStack.core.resetDemand(SCOPE, handKey); load(); };

  const h = home && home !== 'failed' ? home : null;
  const words: Words = draft ?? item?.words ?? {}, lacks = item ? missing(item, words) : null;
  const put = (w: Words) => { setDraft({ ...words, ...w }); setSaid(null); };
  const take = (n: Hand | null) => { if (n) { setHand(n); setTried(false); document.querySelector('[data-translate-top]')?.scrollIntoView({ block: 'end' }); } };

  const pick = async (code: string) => {
    if (busy || !h) return;
    setBusy('pick'); setSaid(null);
    const r = await ask('translate_set_from', { p_code: code });
    if (r?.status === 'Translate.saved') { setHome({ ...h, from: code }); setPicking(false); setHand(null); const n = await ask<Hand>('translate_next'); setHand(n ?? 'failed'); } else setSaid({ bad: true, words: t('tr_failed') });
    setBusy(null);
  };
  const skip = async () => {
    if (busy || !item) return;
    setBusy('skip'); setSaid(null);
    const n = await ask<Hand>('translate_next', { p_skip: item.translation_id });
    if (n) take(n); else setSaid({ bad: true, words: t('tr_failed') });
    setBusy(null);
  };
  const send = async () => {
    if (busy || !item || !h) return;
    setTried(true); setSaid(null);
    if (lacks) return;
    setBusy('send');
    const r = await ask('translate_save', { p_id: item.translation_id, p_words: { text: words.text, why: words.why, options: words.options ?? {} } });
    const sent = r?.status === 'Translate.sent';
    if (sent || r?.status === 'Translate.gone') {
      setDraft(null);
      if (sent) setHome({ ...h, waiting: h.waiting + 1 });
      take(await ask<Hand>('translate_next') ?? { status: 'Translate.busy' });
      setSaid({ bad: !sent, words: t(sent ? 'tr_sent' : 'tr_gone') });
    } else setSaid({ bad: true, words: t('tr_failed') });
    setBusy(null);
  };
  const fix = async () => {
    if (busy || !h?.back.length) return;
    setBusy('skip'); setSaid(null);
    const first = h.back[0], r = await ask<Hand>('translate_fix', { p_id: first.translation_id });
    if (r) { setHome({ ...h, back: h.back.slice(1) }); if (r.item) take(r); else setSaid({ bad: true, words: t('tr_gone') }); } else setSaid({ bad: true, words: t('tr_failed') });
    setBusy(null);
  };

  const name = (code: string) => h?.languages.find((l) => l.code === code)?.name ?? code.toUpperCase();
  const choosing = !!h && (picking || !h.from), status = hand && hand !== 'failed' ? hand.status : null;
  const none = status === 'Translate.wait_for_check' ? 'wait' : status === 'Translate.enough_today' ? 'today' : status === 'Translate.busy' ? 'busy' : 'none';
  const pays = h?.writer_share != null ? t('tr_pay', { p: String(h.writer_share), q: String(100 - h.writer_share) }) : null;
  const problem = said?.bad ? said.words : tried && lacks ? t(`tr_need_${lacks}`) : null;

  return (
    <Scaffold appBar={<Header title={t('cb_translate')} theme={theme} onBack={back} position="static" />}>
      <div className={styles.page} data-translate-top>
        {home === 'failed' || (hand === 'failed' && !choosing) ? (
          <div className={flow.state}><p>{t('cf_load_failed')}</p><button type="button" className={flow.quiet} onClick={again}>{t('try_again')}</button></div>
        ) : !h || (!hand && !choosing) ? <div className={styles.wait} aria-hidden="true" />
        : h.status !== 'Translate.ok' ? <div className={flow.state}><p>{t('tr_not_yours')}</p></div>
        : choosing ? (
          <>
            <h2 className={styles.big}>{t('tr_pick')}</h2>
            <p className={styles.muted}>{t('tr_pick_note', { language: name(h.into) })}</p>
            {pays && <p className={styles.pays}>{pays}</p>}
            <div className={styles.tiles}>{h.languages.filter((l) => l.code !== h.into).map((l) => (
              <button key={l.code} type="button" disabled={!!busy} onClick={() => void pick(l.code)}><LanguageMark code={l.code} size={48} />{l.name}</button>
            ))}</div>
            {said && <p className={styles.problem} role="alert">{said.words}</p>}
          </>
        ) : (
          <>
            <div className={styles.pair}>
              <LanguageMark code={h.from!} size={26} />{name(h.from!)}<ChevronRightIcon size={18} aria-hidden="true" /><LanguageMark code={h.into} size={26} />{name(h.into)}
              <button type="button" onClick={() => setPicking(true)}>{t('tr_change')}</button>
            </div>
            {pays && <p className={styles.pays}>{pays}</p>}
            {!h.proven && (
              <div className={styles.prove}><div aria-hidden="true">{Array.from({ length: h.prove }, (_, i) => <i key={i} data-on={i < h.approved} />)}</div>{t('tr_prove', { n: String(Math.min(h.approved, h.prove)), of: String(h.prove) })}</div>
            )}
            {h.back.length > 0 && <button type="button" className={styles.fixes} disabled={!!busy} onClick={() => void fix()}>{t(h.back.length === 1 ? 'tr_back_one' : 'tr_back', { n: String(h.back.length) })}<ChevronRightIcon size={18} aria-hidden="true" /></button>}
            {said && !said.bad && <p className={styles.said} role="status">{said.words}</p>}
            {!item ? (
              <div className={styles.none}>
                <div aria-hidden="true"><FeedScene scene="world" live still /></div>
                <h2>{t(`tr_${none}`)}</h2><p>{t(`tr_${none}_note`)}</p>
                {none === 'busy' && <button type="button" className={flow.quiet} onClick={again}>{t('try_again')}</button>}
              </div>
            ) : (
              <div className={styles.work}>
                <SourceCard item={item} />
                <form className={styles.form} key={item.translation_id} onSubmit={(e) => { e.preventDefault(); void send(); }}>
                  {item.reason && <p className={styles.reason}><b>{t('tr_why_back')}</b>{item.reason}</p>}
                  <label className={styles.field}>{t('tr_in', { language: name(item.into) })}
                    <textarea className={styles.input} lang={item.into} rows={item.kind === 'question' ? 2 : 1} maxLength={item.kind === 'question' ? CAPS.translated.question : 80} value={words.text ?? ''} aria-invalid={tried && (lacks === 'text' || lacks === 'same')} onChange={(e) => put({ text: e.target.value })} />
                  </label>
                  {item.source.options.map((o) => (
                    <label key={o.id} className={styles.field}><span lang={item.from}>{o.text}</span>
                      <input className={styles.input} lang={item.into} maxLength={CAPS.translated.answer} value={words.options?.[o.id] ?? ''} aria-invalid={tried && ((lacks === 'options' && !words.options?.[o.id]?.trim()) || lacks === 'twice')} onChange={(e) => put({ options: { ...words.options, [o.id]: e.target.value } })} />
                    </label>
                  ))}
                  {item.source.why && (
                    <label className={styles.field}>{t('tr_why')}<span lang={item.from}>{item.source.why}</span>
                      <textarea className={styles.input} lang={item.into} rows={2} maxLength={CAPS.translated.why} value={words.why ?? ''} aria-invalid={tried && lacks === 'why'} onChange={(e) => put({ why: e.target.value })} />
                    </label>
                  )}
                  {problem && <p className={styles.problem} role="alert">{problem}</p>}
                  <button type="submit" hidden aria-hidden="true" tabIndex={-1} />
                  <div className={styles.foot}><button type="button" className={styles.quiet} disabled={!!busy} onClick={() => void skip()}>{t('tr_skip')}</button></div>
                  <FloatingActionSpacer />
                </form>
              </div>
            )}
          </>
        )}
        {item && h && !choosing && <FloatingAction label={t('tr_send')} onClick={() => void send()} align="center" wide loading={busy === 'send'} />}
      </div>
    </Scaffold>
  );
}
