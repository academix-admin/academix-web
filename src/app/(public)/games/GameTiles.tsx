'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { useLanguage } from '@/context/LanguageContext';
import StoryArt from '@/app/(public)/story/StoryArt';
import { GAMES, fullScore, gameDevice, said, todaysGame } from '@/lib/games/game-rules';
import styles from './games.module.css';

/** True once a tile was tapped here: the page before a game is then ours, the Quiz tab or all the games, and its back button returns there. */
export const tapped = { here: false };

/** Every game, each its own picture. Today's stands first and large; the stories and the quiz about yourself are games too. */
export default function GameTiles() {
  const { t, lang } = useLanguage();
  const [today, setToday] = useState(GAMES[0].id), [kept, setKept] = useState<ReturnType<typeof gameDevice.read>>({});
  useEffect(() => { setToday(todaysGame().id); setKept(gameDevice.read()); }, []);
  const games = [...GAMES].sort((a, b) => Number(b.id === today) - Number(a.id === today));
  const tiles = [
    ...games.map((g) => ({ href: `/games/${g.id}`, at: g.at, who: [g.face], title: said(g.title, lang), line: said(g.line, lang), best: kept[g.id]?.best ? t('gm_best', { n: String(kept[g.id].best), total: String(fullScore(g)) }) : null })),
    { href: '/story', at: 'parlour', who: ['uncle-hold-laugh-phone'], title: t('st_title'), line: t('st_line'), best: null },
    { href: '/try/quiz', at: 'market', who: ['pal-point-laugh'], title: t('gm_know'), line: t('gm_know_line'), best: null },
  ];
  return (
    <ul className={styles.tiles}>
      {tiles.map((x, i) => (
        <li key={x.href} data-big={i === 0 || undefined}>
          <Link href={x.href} onClick={() => { tapped.here = true; }}>
            <StoryArt at={x.at} who={x.who} />
            <span className={styles.name}>{i === 0 && <em>{t('gm_today')}</em>}<b>{x.title}</b>{(i === 0 || x.best) && <span>{x.best ?? x.line}</span>}</span>
          </Link>
        </li>
      ))}
    </ul>
  );
}
