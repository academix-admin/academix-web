import { notFound } from 'next/navigation';
import { pageMeta } from '@/lib/seo';
import { STORIES, endingOf, storyOf } from '@/lib/story/story-rules';
import StoryPlay from '../StoryPlay';

type Props = { params: Promise<{ id: string }>; searchParams: Promise<{ e?: string }> };
export const generateStaticParams = () => STORIES.map((s) => ({ id: s.id }));

/** `?e=`: the ending the sender reached, so the preview is a dare. */
export async function generateMetadata({ params, searchParams }: Props) {
  const { id } = await params, { e } = await searchParams, s = storyOf(id), end = endingOf(s, e);
  if (!s) return {};
  return pageMeta({ title: `${s.title.en}: you choose`, description: `${s.line.en} Every choice changes what happens. Free, no account.`, path: `/story/${s.id}`,
    ...(end ? { shareTitle: `I ended as “${end.en}”. What will you get?`, picture: `/card/story/${s.id}?e=${e}`, link: `/story/${s.id}?e=${e}` } : { shareTitle: s.line.en, picture: `/card/story/${s.id}` }) });
}
export default async function Page({ params }: Props) {
  const s = storyOf((await params).id);
  if (!s) notFound();
  return <StoryPlay key={s.id} story={s} />;
}
