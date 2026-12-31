import { pageMeta } from '@/lib/seo';
import GameShelf from './GameShelf';

export const metadata = pageMeta({ title: 'Quick games', description: 'Guess from three clues, find the odd one out, true or false, puzzles and capitals. Free, no account needed.', path: '/games', picture: '/card/game/who-am-i' });
export default function Page() { return <GameShelf />; }
