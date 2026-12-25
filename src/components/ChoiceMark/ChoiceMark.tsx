'use client';

import styles from './ChoiceMark.module.css';

/**
 * The picture beside a choice, in a picker's row and in the field once chosen (owner, 25 Dec: no plain
 * text choices). The files are bundled (public/assets), so they show at once and on a slow connection;
 * the app has the same ones (academix_choice_mark.dart). Decorative: the words say the same.
 */

// Round flags, HatScripts/circle-flags (MIT), one per country sign-up can offer. Add the file with the country.
const FLAGS = new Set(['RW', 'NG', 'BJ', 'BF', 'CI', 'GW', 'ML', 'NE', 'SN', 'TG', 'CM', 'GA', 'TD', 'CF', 'GQ', 'CG', 'ZM', 'UG', 'GH', 'KE', 'TZ']);

type Size = { size?: number };

// eslint-disable-next-line @next/next/no-img-element -- small bundled SVGs: nothing for the optimiser to do
const Picture = ({ src, size = 28 }: { src: string } & Size) => <img src={src} alt="" width={size} height={size} className={styles.mark} />;

/** Two letters on a coloured disc, for a choice with no picture of its own. */
export function LetterMark({ text, tone = 0, size = 28 }: { text: string; tone?: number } & Size) {
  return <span aria-hidden="true" className={`${styles.mark} ${styles.letters}`} data-tone={tone % 4} style={{ width: size, height: size, fontSize: size * 0.42 }}>{text}</span>;
}

export function CountryFlag({ iso, size }: { iso: string } & Size) {
  const code = iso.toUpperCase();
  return FLAGS.has(code) ? <Picture src={`/assets/flags/${code.toLowerCase()}.svg`} size={size} /> : <LetterMark text={code} size={size} />;
}

const LANGUAGE_TONES: Record<string, number> = { EN: 0, FR: 1 };
export function LanguageMark({ code, size }: { code: string } & Size) {
  const c = code.slice(0, 2).toUpperCase();
  return <LetterMark text={c.charAt(0) + c.slice(1).toLowerCase()} tone={LANGUAGE_TONES[c] ?? 2} size={size} />;
}

export function GenderFigure({ gender, size = 40 }: { gender: 'Male' | 'Female' } & Size) {
  return <Picture src={`/assets/figures/${gender.toLowerCase()}.svg`} size={size} />;
}

/** What a select field shows once something is chosen: its picture, then its name. */
export function Chosen({ mark, children }: { mark: React.ReactNode; children: React.ReactNode }) {
  return <span className={styles.chosen}>{mark}<span className={styles.name}>{children}</span></span>;
}
