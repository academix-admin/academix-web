import type { Metadata } from 'next';
import PractiseTopics from './PractiseTopics';

export const metadata: Metadata = {
  title: 'Practise free | Academix',
  description: 'Practise a topic on Academix for free: no account, nothing to pay. Right or wrong after each question.',
  openGraph: { title: 'Practise free on Academix', description: 'No account, nothing to pay. Right or wrong after each question.', type: 'website' },
};

export default function Page() {
  return <PractiseTopics />;
}
