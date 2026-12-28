import { memo, useEffect, useId, useSyncExternalStore } from 'react';
import { preload } from 'react-dom';
import { readLook } from '@/lib/pictures/looks';
import { loadPart, onParts, partFile } from '@/lib/pictures/part-files';
import styles from './FeedScene.module.css';

/**
 * A quiz's drawn picture, put together from its code (`trophy-0k`; src/lib/pictures/looks.ts). It moves only while `live`, so a feed
 * animates one card at a time. `still` is for lists and tiles: the subject, cropped to it.
 */
/** Fetches a picture's drawings before it is seen. */
export const prepareScene = (code: string) => { const l = readLook(code); if (l.back !== null) loadPart(`back${l.back}`); loadPart(l.part); };
export const hotOf = (code: string) => readLook(code).colours[2];

function usePart(key: string | null) {
  useEffect(() => { if (key) loadPart(key); }, [key]);
  return useSyncExternalStore(onParts, () => (key ? partFile(key) : null), () => null);
}
function FeedScene({ scene, live = false, still = false, flip = false, className }: { scene: string; live?: boolean; still?: boolean; flip?: boolean; className?: string }) {
  const id = useId().replace(/[^a-zA-Z0-9]/g, '');
  const look = readLook(scene), [top, bottom] = look.colours, mirror = look.mirror ? 'translate(400 0) scale(-1 1)' : undefined;
  // Drawn on the web server, the page asks for its picture at once instead of when the code has arrived.
  if (typeof window === 'undefined' && live) for (const k of [look.back === null ? null : `back${look.back}`, look.part]) if (k) preload(`/scenes/${k}.svg`, { as: 'fetch', crossOrigin: 'anonymous' });
  const back = usePart(look.back === null ? null : `back${look.back}`), subject = usePart(look.part);
  return (
    <svg
      className={`${styles.scene} ${live || !still ? styles.moves : ''} ${live ? styles.live : ''} ${className ?? ''}`}
      viewBox={still ? '20 120 360 360' : '0 0 400 800'}
      preserveAspectRatio={still ? 'xMidYMid slice' : 'xMidYMin slice'}
      aria-hidden="true"
      focusable="false"
    >
      <defs>
        <linearGradient id={`${id}g`} x2="0" y2="1"><stop stopColor={flip ? bottom : top} /><stop offset="1" stopColor={flip ? top : bottom} /></linearGradient>
      </defs>
      <rect x="-400" width="1200" height="800" fill={`url(#${id}g)`} />
      {/* Our own drawings, never anything a person typed. */}
      <g transform={still || look.back === null ? undefined : 'translate(0 -80)'}>
        {back && <g dangerouslySetInnerHTML={{ __html: back.replaceAll('@', id) }} />}
        {subject && <g className={styles.arrive}><g transform={mirror} dangerouslySetInnerHTML={{ __html: subject.replaceAll('@', id) }} /></g>}
      </g>
    </svg>
  );
}
export default memo(FeedScene);
