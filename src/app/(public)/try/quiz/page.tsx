import { pageMeta } from '@/lib/seo';
import TryQuiz from './TryQuiz';

export const metadata = pageMeta({ title: 'How well do your friends know you?', description: 'Make a quiz about yourself in a minute and share it on your status. Friends play free, no account needed.', path: '/try/quiz' });

export default function Page() {
  return <TryQuiz />;
}
