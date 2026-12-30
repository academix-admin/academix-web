import { pageMeta } from '@/lib/seo';
import StoryShelf from './StoryShelf';

export const metadata = pageMeta({ title: 'Stories you control', description: 'You choose what happens next. Funny Nigerian stories with many endings, free, no account needed.', path: '/story', picture: '/card/story/wrong-group' });
export default function Page() { return <StoryShelf />; }
