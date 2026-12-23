import type { Metadata } from 'next';
import TryQuiz from './TryQuiz';

export const metadata: Metadata = {
  title: 'How well do your friends know you? | Academix',
  description: 'Make a quiz about yourself in a minute and share it on your status. Friends play free, no account needed.',
  openGraph: { title: 'How well do your friends know you?', description: 'Make a quiz about yourself and share it. Free, no account needed.', type: 'website' },
};

export default function Page() {
  return <TryQuiz />;
}
