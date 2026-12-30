import { memo } from 'react';
import { art } from '@/lib/story/story-rules';
import styles from './story.module.css';

/** Where it happens and who is there. The first person faces right, the second faces them. Whoever speaks stands out. */
function StoryArt({ at, who, by }: { at: string; who: string[]; by?: string }) {
  return (
    <div className={styles.art} aria-hidden="true">
      {/* eslint-disable-next-line @next/next/no-img-element -- our own 3 KB drawings: nothing to resize */}
      <img key={at} className={styles.place} src={art(at)} alt="" />
      <div className={styles.people} data-many={who.length > 1 || undefined}>
        {who.map((w, i) => (
          // eslint-disable-next-line @next/next/no-img-element
          <span key={w.split('-')[0]} data-side={i ? 'right' : 'left'} data-quiet={(by && !w.startsWith(by)) || undefined}><img key={w} src={art(w)} alt="" /></span>
        ))}
      </div>
    </div>
  );
}
export default memo(StoryArt);
