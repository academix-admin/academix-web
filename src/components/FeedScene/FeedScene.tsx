import { memo, useId } from 'react';
import scenes from './scenes.json';
import styles from './FeedScene.module.css';

/**
 * A quiz's drawn picture (scripts/feed-scenes.mjs; the app draws the same scenes from assets/scenes). It moves only while `live`, so
 * a feed animates one card at a time. `still` is for lists and tiles: the subject, cropped to it.
 */
export type SceneKey = keyof typeof scenes;
export const SCENE_KEYS = Object.keys(scenes) as SceneKey[];
export const sceneOf = (key: string): SceneKey => (key in scenes ? (key as SceneKey) : 'world');
export const hotOf = (key: string) => scenes[sceneOf(key)].hot;

function FeedScene({ scene, live = false, still = false, flip = false, className }: { scene: string; live?: boolean; still?: boolean; flip?: boolean; className?: string }) {
  const id = useId().replace(/[^a-zA-Z0-9]/g, '');
  const s = scenes[sceneOf(scene)];
  return (
    <svg
      className={`${styles.scene} ${live ? styles.live : ''} ${className ?? ''}`}
      viewBox={still ? '20 120 360 360' : '0 0 400 800'}
      preserveAspectRatio={still ? 'xMidYMid slice' : 'xMidYMin slice'}
      aria-hidden="true"
      focusable="false"
    >
      <defs>
        <linearGradient id={`${id}g`} x2="0" y2="1"><stop stopColor={flip ? s.to : s.from} /><stop offset="1" stopColor={flip ? s.from : s.to} /></linearGradient>
      </defs>
      <rect width="400" height="800" fill={`url(#${id}g)`} />
      {/* Our own drawings, never anything a person typed. */}
      <g className={styles.zoom} dangerouslySetInnerHTML={{ __html: s.svg.replaceAll('@', id) }} />
    </svg>
  );
}
export default memo(FeedScene);
