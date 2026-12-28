'use client';

import { useEffect, useMemo, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { useToast } from '@academix-admin/toast';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { usePictureDesk } from '@/lib/stacks/picture-desk-stack';
import { PLACE_KEYS, placePicture, type Place } from '@/lib/place-pictures';
import type { Kind } from '@/lib/pictures/desk';
import { familyOf, lookName, partOf, plain, readBeat, recolour, suggest, suggestBeats, topicLook } from '@/lib/pictures/looks';
import { feedSound } from '@/lib/feed/feed-sound';
import FeedScene from '@/components/FeedScene/FeedScene';
import { ChosenPicture } from '@/components/PlacePicture/PlacePicture';
import PicturePicker from '@/components/PicturePicker/PicturePicker';
import PageLoading from '@/components/Skeleton/PageLoading';
import { CheckIcon, SoundOnIcon } from '@/components/Icons/Icons';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import actions from '@/styles/actions.module.css';
import dress from '../../home-stack/share-maker/feed-dressing.module.css';
import bank from '../question-bank/question-bank.module.css';
import styles from './picture-desk.module.css';

const STEP = 12;

/** One place or one word: how it looks now, every drawing to choose from, and the way back to the original. */
export default function PictureChoice({ kind, name }: { kind: Kind; name: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const toast = useToast();
  const desk = usePictureDesk(lang, userData?.usersUsername ?? '');
  const place = kind === 'place' && PLACE_KEYS.includes(name as Place) ? (name as Place) : null;
  const title = place ? t(`pd_place_${place}`) : name;
  nav.title(title);
  const now = desk.page?.chosen.find((c) => c.kind === kind && c.key === name.trim().toLowerCase());
  // undefined: not touched here; null: back to the original.
  const [picture, setPicture] = useState<string | null | undefined>(undefined);
  const [beat, setBeat] = useState<string | null | undefined>(undefined);
  const [find, setFind] = useState('');
  const [turn, setTurn] = useState(0);
  const [shown, setShown] = useState(STEP);
  const [busy, setBusy] = useState(false);
  const [adding, setAdding] = useState(false);
  useEffect(() => () => feedSound.stop(), []);

  const shownPicture = picture === undefined ? now?.picture ?? null : picture, shownBeat = beat === undefined ? now?.beat ?? null : beat;
  const words = place ? title : name;
  const all = useMemo(() => suggest({ family: familyOf(words), text: words, turn }), [words, turn]);
  const list = find.trim() ? all.filter((k) => plain(`${lookName(k, 'en')} ${lookName(k, 'fr')} ${partOf(k)}`).includes(plain(find).trim())) : all;
  const beats = useMemo(() => suggestBeats(familyOf(words), words), [words]);
  const changed = shownPicture !== (now?.picture ?? null) || shownBeat !== (now?.beat ?? null);

  const save = async (p: string | null, b: string | null) => {
    setBusy(true);
    const did = await desk.save(kind, name, p, b);
    setBusy(false);
    toast.show({ id: 'pd-save', tone: did ? 'success' : 'error', message: t(did ? 'pd_saved' : 'fd_not_saved') });
    if (did) void nav.pop();
  };
  const original = place
    // eslint-disable-next-line @next/next/no-img-element -- our own drawing, 3 KB
    ? <img src={placePicture(place)} alt="" />
    : <FeedScene scene={topicLook(name)} still live />;

  return (
    <Scaffold appBar={<Header title={title} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {desk.status === 'loading' ? <PageLoading card onRetry={desk.reload} />
          : !desk.page ? <div className={bank.state}><p>{t(desk.status === 'denied' ? 'pc_denied' : 'cf_load_failed')}</p>{desk.status === 'failed' && <button type="button" className={bank.quiet} onClick={desk.reload}>{t('try_again')}</button>}</div>
          : (
            <div className={styles.choice}>
              <section className={styles.now}>
                <div className={styles.big}>{shownPicture ? <ChosenPicture picture={shownPicture}>{original}</ChosenPicture> : original}</div>
                <p className={bank.sub}>{changed ? t('pd_new') : now && (now.picture || now.beat) ? t('pd_by_on', { name: now.by, date: new Date(now.at).toLocaleDateString(lang, { day: 'numeric', month: 'short', year: 'numeric' }) }) : t('pd_original')}</p>
                <button type="button" className={actions.primary} disabled={!changed || busy} onClick={() => void save(shownPicture, shownBeat)}>{t('save_text')}</button>
                {now && (now.picture || now.beat) && <button type="button" className={actions.secondary} disabled={busy} onClick={() => void save(null, null)}>{t('pd_put_back')}</button>}
              </section>
              <div className={styles.pick}>
                <TextInput id="pd-find" name="pd-find" label={t('pd_find_drawing')} hint={t('pd_find_drawing_hint')} value={find} onChange={(v) => { setFind(v); setShown(STEP); }} autoComplete="off" classNames={authFieldClasses('default')} />
                {list.length === 0 ? <p className={bank.state}>{t('pd_no_drawing')}</p> : (
                  <div className={dress.grid} role="group" aria-label={t('fd_picture')}>
                    {list.slice(0, shown).map((k) => (
                      <button key={k} type="button" className={dress.tile} aria-pressed={shownPicture === k} aria-label={lookName(k, lang)} onClick={() => setPicture(k)}><FeedScene scene={k} still /><em aria-hidden="true"><CheckIcon size={16} /></em></button>
                    ))}
                  </div>
                )}
                <div className={dress.more}>
                  {list.length > shown && <button type="button" onClick={() => setShown((n) => n + STEP)}>{t('fd_more_pictures')}</button>}
                  <button type="button" onClick={() => { setTurn((n) => n + 1); if (shownPicture && !shownPicture.startsWith('https:')) setPicture(recolour(shownPicture)); }}>{t('fd_other_colours')}</button>
                  {place && !adding && <button type="button" onClick={() => setAdding(true)}>{t('pd_own')}</button>}
                </div>
                {place && adding && <div className={styles.own}><PicturePicker value={shownPicture?.startsWith('https:') ? shownPicture : null} onChange={setPicture} ratio={1} label={t('pd_own')} note={t('pd_own_note')} /></div>}
                {!place && (
                  <fieldset className={dress.set}>
                    <legend>{t('fd_beat')}</legend>
                    <div className={dress.beats}>
                      {beats.map((k) => (
                        <button key={k} type="button" className={dress.pill} aria-pressed={shownBeat === k} onClick={() => { feedSound.init(); feedSound.combo(3); feedSound.play(k); setBeat(shownBeat === k ? null : k); }}><b aria-hidden="true"><SoundOnIcon size={18} /></b>{t(`fd_beat_${readBeat(k).song}`)}</button>
                      ))}
                    </div>
                  </fieldset>
                )}
              </div>
            </div>
          )}
      </div>
    </Scaffold>
  );
}
