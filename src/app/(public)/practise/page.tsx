import { pageMeta } from '@/lib/seo';
import PractiseTopics from './PractiseTopics';

export const metadata = pageMeta({ title: 'Practise free', description: 'Practise a topic for free: no account, nothing to pay. Right or wrong after each question.', path: '/practise' });

export default function Page() {
  return <PractiseTopics />;
}
