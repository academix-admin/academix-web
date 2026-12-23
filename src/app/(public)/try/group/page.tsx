import type { Metadata } from 'next';
import TryGroup from './TryGroup';

export const metadata: Metadata = {
  title: 'Quizzes for your class or group | Academix',
  description: 'Make a group, write a quiz, share the link. Your class, church or friends play free, no account needed, and the leaderboard fills.',
  openGraph: { title: 'Quizzes for your class or group, free', description: 'Make a group and a quiz in minutes. No account needed to start.', type: 'website' },
};

export default function Page() {
  return <TryGroup />;
}
