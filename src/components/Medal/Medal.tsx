import { useId } from 'react';
import styles from './Medal.module.css';

/** One sign for each thing people do, by the name the server gives it. The app's `goal_medal.dart` holds the same drawings. */
export const SIGNS: Record<string, string> = {
  bolt: 'M13 2 5 13.5h5.2L9 22l8.5-12H12.2L13 2Z',
  target: 'M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm0 3.2a6.8 6.8 0 1 1 0 13.6 6.8 6.8 0 0 1 0-13.6Zm0 3.3a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7Z',
  flag: 'M5 2.5a1.2 1.2 0 0 1 2.4 0V4h10.9a1 1 0 0 1 .84 1.54L16.6 9.5l2.54 3.96a1 1 0 0 1-.84 1.54H7.4v6.5a1.2 1.2 0 0 1-2.4 0v-19Z',
  face: 'M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20ZM8.6 8a1.5 1.5 0 1 1 0 3 1.5 1.5 0 0 1 0-3Zm6.8 0a1.5 1.5 0 1 1 0 3 1.5 1.5 0 0 1 0-3ZM7.3 13.6h9.4a4.8 4.8 0 0 1-9.4 0Z',
  friends: 'M8.5 4a3.8 3.8 0 1 0 0 7.6 3.8 3.8 0 0 0 0-7.6Zm7.7 1.2a3.2 3.2 0 1 0 0 6.4 3.2 3.2 0 0 0 0-6.4ZM8.5 13C4.8 13 2 15 2 17.8V20h13v-2.2C15 15 12.2 13 8.5 13Zm7.7 0c-.5 0-1 .05-1.5.14 1.4 1.15 2.3 2.75 2.3 4.66V20h5v-1.8c0-2.9-2.5-5.2-5.8-5.2Z',
  pen: 'm15.2 3.6 5.2 5.2L9 20.2l-5.7 1.1a.6.6 0 0 1-.7-.7L3.8 15 15.2 3.6Zm1.5-1.4a1.8 1.8 0 0 1 2.5 0l2.6 2.6a1.8 1.8 0 0 1 0 2.5l-.5.5-5.1-5.1.5-.5Z',
  flame: 'M12.6 1.8c.7 3.4-.6 5.2-2.2 7-1.5 1.7-3.6 3.7-3.6 7a7.2 7.2 0 0 0 5.2 6.5c-1-1-1.7-2.2-1.7-3.7 0-2 1.5-3.2 2.3-4.8 1.9 1.3 2.9 3 2.9 5 0 1.3-.5 2.5-1.4 3.4a7.2 7.2 0 0 0 5-6.7c0-5.5-3.7-7.6-4.5-9.3-.4 1-.8 1.6-1.5 2.2.8-2.6.5-4.9-.5-6.6Z',
  compass: 'M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm5 5-3.4 6.6L7 17l3.4-6.6L17 7Zm-5 3.9a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 0 0 0-2.2Z',
  gem: 'M7 3h10l5 6.2L12 21.5 2 9.2 7 3Zm.8 2.3L5 8.7h4L7.8 5.3Zm8.4 0L15 8.7h4l-2.8-3.4ZM12 4.9l-1.3 3.8h2.6L12 4.9Zm-6 6 4.7 5.8L9 10.9H6Zm12 0h-3l-1.7 5.8L18 10.9Z',
  heart: 'M12 21.2 10.5 19.9C5.2 15 2 12.1 2 8.5A5.4 5.4 0 0 1 7.5 3c1.7 0 3.4.8 4.5 2.1A6 6 0 0 1 16.5 3 5.4 5.4 0 0 1 22 8.5c0 3.6-3.2 6.5-8.5 11.4L12 21.2Z',
  send: 'M21.7 2.3a1 1 0 0 0-1-.25L3 7.4a1 1 0 0 0-.1 1.87l7 3.16 3.16 7a1 1 0 0 0 1.87-.1L21.95 3.3a1 1 0 0 0-.25-1ZM11.2 11.4l-.1.1L17 7l-4.5 5.9-1.3-1.5Z',
  chest: 'M6 4h12a4 4 0 0 1 4 4v3h-7.5V9.5h-5V11H2V8a4 4 0 0 1 4-4ZM2 13h7.5v2.5h5V13H22v6a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1v-6Z',
  crowd: 'M12 3a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7ZM5 6a2.7 2.7 0 1 0 0 5.4A2.7 2.7 0 0 0 5 6Zm14 0a2.7 2.7 0 1 0 0 5.4A2.7 2.7 0 0 0 19 6Zm-7 5.5c-3.3 0-6 2-6 4.9V20h12v-3.6c0-2.9-2.7-4.9-6-4.9ZM4.7 13C2.2 13.1.5 14.7.5 16.9V20h3.7v-3.6c0-1.2.3-2.3.9-3.2l-.4-.2Zm14.6 0-.4.2c.6.9.9 2 .9 3.2V20h3.7v-3.1c0-2.2-1.7-3.8-4.2-3.9Z',
  crown: 'M3 7.5 7.5 11 12 4l4.5 7L21 7.5 19.3 17H4.7L3 7.5ZM5 18.6h14V21H5v-2.4Z',
  key: 'M15.5 2.5a6 6 0 0 0-5.7 7.9L2.5 17.7V21.5H7v-2.3h2.3v-2.3h2.2l1.7-1.7a6 6 0 1 0 2.3-12.7Zm1.7 2.9a1.8 1.8 0 1 1 0 3.6 1.8 1.8 0 0 1 0-3.6Z',
  sun: 'M12 6.5a5.5 5.5 0 1 0 0 11 5.5 5.5 0 0 0 0-11ZM10.9 1h2.2v3.4h-2.2V1Zm0 18.6h2.2V23h-2.2v-3.4ZM1 10.9h3.4v2.2H1v-2.2Zm18.6 0H23v2.2h-3.4v-2.2ZM3.4 5 5 3.4l2.4 2.4-1.6 1.6L3.4 5Zm13.2 13.2 1.6-1.6 2.4 2.4L19 20.6l-2.4-2.4ZM19 3.4 20.6 5l-2.4 2.4-1.6-1.6L19 3.4ZM5.8 16.6l1.6 1.6L5 20.6 3.4 19l2.4-2.4Z',
  moon: 'M12.3 2.2a7.5 7.5 0 0 0 9.5 9.6A9.9 9.9 0 1 1 12.3 2.2Z',
  secret: 'M12 2a5 5 0 0 0-5 5v2.5H5.5A1.5 1.5 0 0 0 4 11v9a1.5 1.5 0 0 0 1.5 1.5h13A1.5 1.5 0 0 0 20 20v-9a1.5 1.5 0 0 0-1.5-1.5H17V7a5 5 0 0 0-5-5Zm0 2.3A2.7 2.7 0 0 1 14.7 7v2.5H9.3V7A2.7 2.7 0 0 1 12 4.3Z',
  star: 'M12 17.3 18.2 21l-1.6-7L22 9.2l-7.2-.6L12 2 9.2 8.6 2 9.2 7.5 14l-1.7 7L12 17.3Z',
};
export const sign = (name: string) => SIGNS[name] ?? SIGNS.star;

/** Not won, bronze, silver, gold, diamond: the light, the metal, its dark edge, the sign. */
export const METALS = [['#d9ded9', '#aab3aa', '#7d877d', '#5f695f'], ['#f7c79b', '#c67a3c', '#8a4b1c', '#5a2c0c'], ['#f7f9fb', '#b9c3cc', '#7c8893', '#3f4a54'], ['#ffe98a', '#f2b21b', '#a86f00', '#6a4300'], ['#c9f6ff', '#4cc3ee', '#1a6fb4', '#0a3b6b']] as const;

/** A medal with the ring that fills to the next one. `tier` 0 is not won yet. */
export default function Medal({ picture, tier, full = 0, size = 84, shine = false }: { picture: string; tier: number; full?: number; size?: number; shine?: boolean }) {
  const id = `medal-${useId().replace(/[^a-zA-Z0-9]/g, '')}`, [light, metal, edge, ink] = METALS[Math.max(0, Math.min(4, tier))], round = 2 * Math.PI * 47;
  return (
    <svg className={`${styles.medal} ${shine ? styles.shine : ''}`} width={size} height={size} viewBox="0 0 100 100" aria-hidden="true" focusable="false">
      <defs><linearGradient id={id} x1="0" y1="0" x2="1" y2="1"><stop stopColor={light} /><stop offset="1" stopColor={metal} /></linearGradient></defs>
      <circle cx="50" cy="50" r="47" fill="none" stroke="var(--line)" strokeWidth="5" />
      {full > 0 && <circle className={styles.ring} cx="50" cy="50" r="47" fill="none" stroke="var(--accent)" strokeWidth="5" strokeLinecap="round" strokeDasharray={`${round * Math.min(1, full)} ${round}`} transform="rotate(-90 50 50)" />}
      <circle cx="50" cy="51.5" r="39" fill={edge} />
      <circle cx="50" cy="49" r="38.5" fill={`url(#${id})`} />
      <circle cx="50" cy="49" r="30.5" fill="none" stroke={edge} strokeOpacity="0.35" strokeWidth="2" />
      <path d={sign(picture)} fill={ink} transform="translate(29.5 28.5) scale(1.71)" />
      <path d="M24 40a29 29 0 0 1 21-19" fill="none" stroke="#fff" strokeOpacity={tier ? 0.75 : 0.4} strokeWidth="4" strokeLinecap="round" />
    </svg>
  );
}
