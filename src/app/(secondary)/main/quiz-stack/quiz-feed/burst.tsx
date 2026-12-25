import { useMemo, type CSSProperties } from 'react';
import styles from './quiz-feed.module.css';

/** The confetti of a right answer: drawn once, gone in a second, still for people who asked for less motion. */
export default function Burst({ hot }: { hot: string }) {
  const bits = useMemo(() => Array.from({ length: 24 }, (_, i) => ({
    background: [hot, '#fff', '#7dffa5'][i % 3], '--x': `${Math.cos(i) * (90 + Math.random() * 130)}px`, '--y': `${Math.sin(i) * (90 + Math.random() * 150) + 60}px`, '--r': `${Math.random() * 700}deg`,
  }) as CSSProperties), [hot]);
  return <div className={styles.burst} aria-hidden="true">{bits.map((s, i) => <i key={i} style={s} />)}</div>;
}
