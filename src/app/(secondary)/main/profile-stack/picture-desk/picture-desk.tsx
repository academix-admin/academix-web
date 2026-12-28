'use client';

import { useMemo, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { ChoiceChips, TextInput } from '@academix-admin/forms';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { usePictureDesk } from '@/lib/stacks/picture-desk-stack';
import { PLACE_KEYS } from '@/lib/place-pictures';
import type { Kind } from '@/lib/pictures/desk';
import { plain, topicLook, unmatched } from '@/lib/pictures/looks';
import FeedScene from '@/components/FeedScene/FeedScene';
import PlacePicture, { ChosenPicture } from '@/components/PlacePicture/PlacePicture';
import PageLoading from '@/components/Skeleton/PageLoading';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import ads from '../../shared/ads/ads.module.css';
import bank from '../question-bank/question-bank.module.css';
import styles from './picture-desk.module.css';

type Tab = 'places' | 'words' | 'needs';
const STEP = 30;

/**
 * Which picture stands where, for administrators (owner, 28 Dec 2026): the places on the website, the topics and words quizzes are
 * about, and the newest quizzes no drawing has a word for. One list at a time.
 */
export default function PictureDesk() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('pd_title'));
  const { page, status, reload } = usePictureDesk(lang, userData?.usersUsername ?? '');
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  const [tab, setTab] = useState<Tab>('places');
  const [text, setText] = useState('');
  const [shown, setShown] = useState(STEP);
  const open = (kind: Kind, name: string) => void nav.push('picture_choice', { kind, name });

  const chosen = useMemo(() => new Map((page?.chosen ?? []).filter((c) => c.kind === 'word' && (c.picture || c.beat)).map((c) => [c.key, c])), [page?.chosen]);
  const wanted = plain(text).trim();
  const words = useMemo(() => {
    const all = [...chosen.keys(), ...(page?.topics ?? []).filter((x) => !chosen.has(x.trim().toLowerCase()))];
    return wanted ? all.filter((w) => plain(w).includes(wanted)) : all;
  }, [chosen, page?.topics, wanted]);
  const needs = useMemo(() => (page?.quizzes ?? []).filter((q) => unmatched(q.title)), [page?.quizzes, page?.chosen]); // a word just given a drawing takes its quizzes off the list
  const more = (n: number) => n > shown && <button type="button" className={bank.quiet} onClick={() => setShown((x) => x + STEP)}>{t('fr_more')}</button>;

  return (
    <Scaffold appBar={<Header title={t('pd_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <ChoiceChips<Tab> aria-label={t('pd_title')} value={tab} onChange={(v) => { setTab(v); setShown(STEP); }}
          options={[{ value: 'places', label: t('pd_places') }, { value: 'words', label: t('pd_words') }, { value: 'needs', label: t('pd_needs') }]}
          classNames={{ root: ads.chipsRoot, group: ads.chips, chip: ads.chip, chipSelected: ads.chipOn }} />
        {status === 'loading' ? <PageLoading card onRetry={reload} />
          : status === 'denied' ? <p className={bank.state}>{t('pc_denied')}</p>
          : status === 'failed' ? <div className={bank.state}><p>{t('cf_load_failed')}</p><button type="button" className={bank.quiet} onClick={reload}>{t('try_again')}</button></div>
          : tab === 'places' ? (
            <ul className={styles.places}>
              {PLACE_KEYS.map((k) => (
                <li key={k}><button type="button" onClick={() => open('place', k)}><span className={styles.shot}><PlacePicture place={k} /></span><b>{t(`pd_place_${k}`)}</b></button></li>
              ))}
            </ul>
          ) : tab === 'words' ? (
            <>
              <TextInput id="pd-word" name="pd-word" label={t('pd_find')} hint={t('pd_find_hint')} value={text} onChange={(v) => { setText(v); setShown(STEP); }} autoComplete="off" classNames={authFieldClasses('default')} />
              <ul className={bank.list}>
                {wanted.length >= 2 && !words.some((w) => plain(w) === wanted) && (
                  <li><button type="button" className={bank.row} onClick={() => open('word', text.trim())}><span className={styles.thumb}><FeedScene scene={topicLook(text)} still /></span><span className={bank.who}><span className={bank.name}>{text.trim()}</span><span className={bank.sub}>{t('pd_new_word')}</span></span></button></li>
                )}
                {words.slice(0, shown).map((w) => {
                  const c = chosen.get(w.trim().toLowerCase());
                  return (
                    <li key={w}>
                      <button type="button" className={bank.row} onClick={() => open('word', w)}>
                        <span className={styles.thumb}>{c?.picture ? <ChosenPicture picture={c.picture} live={false} /> : <FeedScene scene={topicLook(w)} still />}</span>
                        <span className={bank.who}><span className={bank.name}>{w}</span>{c && <span className={bank.sub}>{t('pd_by', { name: c.by })}</span>}</span>
                      </button>
                    </li>
                  );
                })}
              </ul>
              {!words.length && !wanted && <p className={bank.state}>{t('pd_no_words')}</p>}
              {more(words.length)}
            </>
          ) : needs.length === 0 ? <p className={bank.state}>{t('pd_no_needs')}</p> : (
            <>
              <p className={bank.sub}>{t('pd_needs_say')}</p>
              <ul className={bank.list}>
                {needs.slice(0, shown).map((q) => (
                  <li key={q.id} className={styles.need}>
                    <span className={styles.thumb}><FeedScene scene={q.scene} still /></span>
                    <span className={bank.who}>
                      <span className={bank.name}>{q.title}</span>
                      <span className={styles.chips}>{[...new Set(q.title.split(/[^\p{L}\p{N}']+/u).filter((w) => w.length >= 4))].map((w) => <button key={w} type="button" onClick={() => open('word', w)}>{w}</button>)}</span>
                    </span>
                  </li>
                ))}
              </ul>
              {more(needs.length)}
            </>
          )}
      </div>
    </Scaffold>
  );
}
