'use client';

import { useEffect } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import FeedScene, { SCENE_KEYS } from '@/components/FeedScene/FeedScene';
import { ChoiceTiles } from '@/components/Steps/Steps';
import { CheckIcon, SoundOnIcon } from '@/components/Icons/Icons';
import { feedSound, BEATS } from '@/lib/feed/feed-sound';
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

/** The picture and the beat. A subject brings both; either can be changed. */
export function FeedDressing({ dress, onScene, onBeat }: { dress: FeedDress; onScene: (k: string) => void; onBeat: (k: string) => void }) {
  const { t } = useLanguage();
  useEffect(() => () => feedSound.stop(), []);
  const hear = (key: string) => { feedSound.init(); feedSound.combo(3); feedSound.play(key); onBeat(key); };
  return (
    <>
      <fieldset className={styles.set}>
        <legend>{t('fd_picture')}</legend>
        <div className={styles.grid}>
          {SCENE_KEYS.map((k) => (
            <button key={k} type="button" className={styles.tile} aria-pressed={dress.scene === k} aria-label={t(`fd_scene_${k}`)} onClick={() => onScene(k)}><FeedScene scene={k} still /><em aria-hidden="true"><CheckIcon size={16} /></em></button>
          ))}
        </div>
      </fieldset>
      <fieldset className={styles.set}>
        <legend>{t('fd_beat')}</legend>
        <div className={styles.beats}>
          {BEATS.map((k) => (
            <button key={k} type="button" className={styles.pill} aria-pressed={dress.beat === k} onClick={() => hear(k)}><b aria-hidden="true"><SoundOnIcon size={18} /></b>{t(`fd_beat_${k}`)}</button>
          ))}
        </div>
      </fieldset>
    </>
  );
}
