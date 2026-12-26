import type { QuestionType } from './question-rules';

const row = (y: number, on: boolean, mark: 'tick' | 'cross' = 'tick') => (
  <g key={y}>
    <rect x="42" y={y} width="76" height="17" rx="8.5" fill={on ? '#c8ff4d' : '#1f4a33'} />
    {on && <path d={mark === 'tick' ? `M50 ${y + 9} l4 4 l7 -8` : `M51 ${y + 5} l7 7 m0 -7 l-7 7`} fill="none" stroke="#0c2414" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" />}
    <rect x="68" y={y + 6} width={on ? 34 : 40} height="5" rx="2.5" fill={on ? '#0c2414' : '#5c8a70'} />
  </g>
);
/** How each kind of question looks when it is played, small: the tile that chooses it. */
export default function TypePicture({ type }: { type: QuestionType }) {
  return (
    <svg viewBox="0 0 160 84" width="100%" height="100%" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
      <rect width="160" height="84" fill="#0f3022" />
      {type === 'one_choice' && [12, 34, 56].map((y) => row(y, y === 34))}
      {type === 'multiple_choice' && [12, 34, 56].map((y) => row(y, y !== 34))}
      {type === 'reverse' && [12, 34, 56].map((y) => row(y, y === 56, 'cross'))}
      {type === 'true_false' && (
        <>
          <circle cx="55" cy="42" r="21" fill="#c8ff4d" /><path d="M46 43 l7 7 l12 -14" fill="none" stroke="#0c2414" strokeWidth="5" strokeLinecap="round" strokeLinejoin="round" />
          <circle cx="107" cy="42" r="21" fill="#ff8a5c" /><path d="M99 34 l16 16 m0 -16 l-16 16" stroke="#3a1206" strokeWidth="5" strokeLinecap="round" />
        </>
      )}
      {type === 'slider' && (
        <>
          <rect x="28" y="46" width="104" height="8" rx="4" fill="#1f4a33" /><rect x="28" y="46" width="66" height="8" rx="4" fill="#c8ff4d" />
          <circle cx="94" cy="50" r="11" fill="#fff" /><rect x="78" y="14" width="32" height="18" rx="6" fill="#c8ff4d" /><path d="M89 32 h10 l-5 6 z" fill="#c8ff4d" />
        </>
      )}
      {type === 'fill_gap' && (
        <>
          <rect x="30" y="22" width="66" height="7" rx="3.5" fill="#5c8a70" /><rect x="102" y="22" width="28" height="7" rx="3.5" fill="#5c8a70" />
          <rect x="30" y="44" width="24" height="7" rx="3.5" fill="#5c8a70" /><rect x="60" y="36" width="58" height="23" rx="7" fill="none" stroke="#c8ff4d" strokeWidth="3" strokeDasharray="6 5" />
          <rect x="68" y="42" width="3" height="11" rx="1.5" fill="#fff" />
        </>
      )}
    </svg>
  );
}
