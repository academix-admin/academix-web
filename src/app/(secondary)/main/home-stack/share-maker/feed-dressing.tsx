'use client';

import { useEffect } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import FeedScene from '@/components/FeedScene/FeedScene';
import { ChoiceTiles } from '@/components/Steps/Steps';
import { CheckIcon, SoundOnIcon } from '@/components/Icons/Icons';
import { feedSound } from '@/lib/feed/feed-sound';
import { lookName, readBeat } from '@/lib/pictures/looks';
import type { FeedDress, FeedTopic } from '@/lib/feed/feed-rules';
import styles from './feed-dressing.module.css';

/** The card as people will meet it, filling in as you type. */
export function FeedLook({ text, scene }: { text: string; scene: string | null }) {
  return (
    <div className={styles.look}>
      {scene ? <FeedScene scene={scene} live /> : null}
      <p>{text}</p>
    </div>
  );
}

/** What it is about, each with its own picture. */
export function TopicTiles({ topics, value, onPick }: { topics: FeedTopic[]; value: string | null; onPick: (k: string) => void }) {
  const { t } = useLanguage();
  return <ChoiceTiles<string> label={t('fd_topic')} value={value} onPick={onPick} options={topics.map((x) => ({ value: x.key, label: x.name, picture: <FeedScene scene={x.key} still /> }))} />;
}

/** The picture and the beat. Both already suit the words; six more of each are always one tap away. */
export function FeedDressing({ dress, pictures, beats, onScene, onBeat, onMore }: {
  dress: FeedDress; pictures: string[]; beats: string[]; onScene: (code: string) => void; onBeat: (code: string) => void; onMore: (what: 'page' | 'colours' | 'beats') => void;
}) {
  const { t, lang } = useLanguage();
  useEffect(() => () => feedSound.stop(), []);
  const hear = (code: string) => { feedSound.init(); feedSound.combo(3); feedSound.play(code); onBeat(code); };
  return (
    <>
      <fieldset className={styles.set}>
        <legend>{t('fd_picture')}</legend>
        <div className={styles.grid}>
          {pictures.map((k) => (
            <button key={k} type="button" className={styles.tile} aria-pressed={dress.scene === k} aria-label={lookName(k, lang)} onClick={() => onScene(k)}><FeedScene scene={k} still /><em aria-hidden="true"><CheckIcon size={16} /></em></button>
          ))}
        </div>
        <div className={styles.more}>
          <button type="button" onClick={() => onMore('page')}>{t('fd_more_pictures')}</button>
          <button type="button" onClick={() => onMore('colours')}>{t('fd_other_colours')}</button>
        </div>
      </fieldset>
      <fieldset className={styles.set}>
        <legend>{t('fd_beat')}</legend>
        <div className={styles.beats}>
          {beats.map((k) => (
            <button key={k} type="button" className={styles.pill} aria-pressed={dress.beat === k} onClick={() => hear(k)}><b aria-hidden="true"><SoundOnIcon size={18} /></b>{t(`fd_beat_${readBeat(k).song}`)}</button>
          ))}
        </div>
        <div className={styles.more}><button type="button" onClick={() => onMore('beats')}>{t('fd_more_beats')}</button></div>
      </fieldset>
    </>
  );
}
