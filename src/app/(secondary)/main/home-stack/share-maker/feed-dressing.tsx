'use client';

import { useEffect } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import FeedScene, { SCENE_KEYS } from '@/components/FeedScene/FeedScene';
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

/** What a quiz wears in the feed. A subject brings a picture and a beat that suit it; both can be changed. */
export function FeedDressing({ topics, dress, onTopic, onScene, onBeat }: { topics: FeedTopic[]; dress: FeedDress; onTopic: (k: string) => void; onScene: (k: string) => void; onBeat: (k: string) => void }) {
  const { t } = useLanguage();
  useEffect(() => () => feedSound.stop(), []);
  const hear = (key: string) => { feedSound.init(); feedSound.combo(3); feedSound.play(key); onBeat(key); };
  return (
    <>
      <fieldset className={styles.set}>
        <legend>{t('fd_topic')}</legend>
        <div className={styles.strip}>
          {topics.map((x) => (
            <button key={x.key} type="button" className={styles.pill} aria-pressed={dress.topic === x.key} onClick={() => onTopic(x.key)}><i><FeedScene scene={x.key} still /></i>{x.name}</button>
          ))}
        </div>
      </fieldset>
      <fieldset className={styles.set}>
        <legend>{t('fd_picture')}</legend>
        <div className={styles.strip}>
          {SCENE_KEYS.map((k) => (
            <button key={k} type="button" className={styles.tile} aria-pressed={dress.scene === k} aria-label={t(`fd_scene_${k}`)} onClick={() => onScene(k)}><FeedScene scene={k} still /><em aria-hidden="true"><CheckIcon size={16} /></em></button>
          ))}
        </div>
      </fieldset>
      <fieldset className={styles.set}>
        <legend>{t('fd_beat')}</legend>
        <div className={styles.strip}>
          {BEATS.map((k) => (
            <button key={k} type="button" className={styles.pill} aria-pressed={dress.beat === k} onClick={() => hear(k)}><b aria-hidden="true"><SoundOnIcon size={18} /></b>{t(`fd_beat_${k}`)}</button>
          ))}
        </div>
      </fieldset>
    </>
  );
}
