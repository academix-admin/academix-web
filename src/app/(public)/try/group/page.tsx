import { pageMeta } from '@/lib/seo';
import TryGroup from './TryGroup';

export const metadata = pageMeta({ title: 'Quizzes for your class or group', description: 'Make a group, write a quiz, share the link. Your class, church or friends play free, no account needed.', path: '/try/group' });

export default function Page() {
  return <TryGroup />;
}
