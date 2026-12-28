'use client';

import { useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { ChoiceChips } from '@academix-admin/forms';
import { Avatar } from '@academix-admin/avatar';
import PageLoading from '@/components/Skeleton/PageLoading';
import { WarningIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { helpService } from '@/lib/help/help-service';
import { helpWords } from '@/lib/help/help-rules';
import { useHelpPublic, useTeam } from '@/lib/stacks/help-stack';
import { momentWords } from '@/utils/moment-words';
import ads from '../ads/ads.module.css';
import styles from '@/components/Help/Help.module.css';

/** Who answers for Academix and how each is doing, and saying that something is slow or down. Administrators only; the server checks. */
export default function HelpTeamPage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('hd_team'));
  const { items, admin, status, reload, save } = useTeam(), { data, reload: again } = useHelpPublic(lang);
  usePageLifecycle(nav, { onResume: () => { reload(); again(); } }, [reload, again]);
  const [who, setWho] = useState(''), [leaving, setLeaving] = useState<string | null>(null), [level, setLevel] = useState<'slow' | 'down'>('slow'), [en, setEn] = useState(''), [fr, setFr] = useState('');
  const [problem, setProblem] = useState<{ at: 'team' | 'state'; words: string } | null>(null), [busy, setBusy] = useState(false), [said, setSaid] = useState(false);
  const act = async (at: 'team' | 'state', go: () => Promise<string>) => { setBusy(true); setProblem(null); setSaid(false); const s = await go(); setBusy(false); if (s !== 'Tell.ok') setProblem({ at, words: t(helpWords(s)) }); return s === 'Tell.ok'; };
  const wrong = (at: 'team' | 'state') => problem?.at === at && <p className={styles.problem} role="alert">{problem.words}</p>, now = data?.status.filter((s) => !s.ended) ?? [];
  return (
    <Scaffold appBar={<Header title={t('hd_team')} theme={theme} onBack={() => void nav.pop()} position="static" />}>
      <div className={styles.page}>
        {status === 'loading' ? <PageLoading card rows={3} onRetry={reload} /> : !admin ? <div className={styles.none}><p>{t(status === 'failed' ? 'cf_load_failed' : 'pc_denied')}</p></div> : <>
          <form className={styles.inField} onSubmit={(e) => { e.preventDefault(); if (who.trim()) void act('team', () => save(who.trim(), null, true)).then((ok) => ok && setWho('')); }}><input value={who} maxLength={40} autoCapitalize="none" placeholder={t('hd_add')} aria-label={t('hd_add')} onChange={(e) => setWho(e.target.value)} /><button className={styles.send} disabled={busy || !who.trim()}>{t('hd_add_go')}</button></form>
          {wrong('team')}
          {items?.length ? <ul className={styles.card}>{items.map((a) => (
            <li key={a.id} className={styles.agent}><Avatar src={a.image} name={a.name} size={44} alt="" /><div><b>{a.name}</b><small>{t(a.on ? 'hd_on_duty' : 'hd_off_duty')} · {t('hd_did', { settled: a.settled ?? 0, holds: a.holds ?? 0 })}{a.stars ? ` · ${t('hd_stars', { n: a.stars })}` : ''}</small></div>
              <button type="button" className={styles.quiet} disabled={busy} onClick={() => { if (leaving !== a.id) setLeaving(a.id); else void act('team', () => save(a.username, null, false)); }} onBlur={() => setLeaving(null)}>{t(leaving === a.id ? 'hd_remove_sure' : 'hd_remove')}</button></li>
          ))}</ul> : <p className={styles.none}>{t('hd_nobody')}</p>}
          <h2 className={styles.heading}>{t('hd_state')}</h2>
          {now.map((s) => <div key={s.id} className={styles.trouble}><WarningIcon size={22} /><span style={{ flex: 1 }}>{s.words}<small>{momentWords(s.at, lang)}</small></span><button type="button" className={styles.quiet} disabled={busy} onClick={() => void act('state', async () => (await helpService.endTrouble(s.id)).status).then((ok) => { if (ok) setSaid(true); })}>{t('hd_over')}</button></div>)}
          <ChoiceChips<'slow' | 'down'> ariaLabel={t('hd_state')} value={level} onChange={setLevel} options={[{ value: 'slow', label: t('hd_slow') }, { value: 'down', label: t('hd_down') }]} classNames={{ root: ads.chipsRoot, group: ads.chips, chip: ads.chip, chipSelected: ads.chipOn }} />
          <input className={styles.email} value={en} maxLength={160} placeholder={t('hd_words_en')} aria-label={t('hd_words_en')} onChange={(e) => setEn(e.target.value)} />
          <form className={styles.inField} onSubmit={(e) => { e.preventDefault(); void act('state', async () => (await helpService.sayTrouble(level, en, fr)).status).then((ok) => { if (ok) { setEn(''); setFr(''); setSaid(true); } }); }}><input value={fr} maxLength={160} placeholder={t('hd_words_fr')} aria-label={t('hd_words_fr')} onChange={(e) => setFr(e.target.value)} /><button className={styles.send} disabled={busy || en.trim().length < 5 || fr.trim().length < 5}>{t('hd_say')}</button></form>
          {wrong('state')}{said && <p role="status">{t('hd_said')}</p>}
        </>}
      </div>
    </Scaffold>
  );
}
