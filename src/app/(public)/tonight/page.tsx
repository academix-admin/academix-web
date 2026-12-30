import type { Metadata } from 'next';
import { pageMeta } from '@/lib/seo';
import { readTonight } from './read-tonight';
import TonightInvite from './TonightInvite';

/** /tonight?ref=<username>: "Join me at 8pm" (ACADEMIX_PLAN Part X, row 7). Opens with no account. */
type Props = { searchParams: Promise<{ ref?: string | string[] }> };
const one = (v?: string | string[]) => (Array.isArray(v) ? v[0] : v)?.replace(/^@/, '');

export async function generateMetadata({ searchParams }: Props): Promise<Metadata> {
  const ref = one((await searchParams).ref), g = await readTonight('en', ref);
  const title = g?.topic ? (g.from ? `${g.from.name} is playing ${g.topic} tonight` : `Tonight's game: ${g.topic}`) : "Tonight's game on Academix";
  const description = g?.topic ? 'A live quiz for coins. Join before it starts.' : 'See the next live quiz, or practise for free.';
  return pageMeta({ title, description, path: '/tonight', link: g?.from ? `/tonight?ref=${g.from.username}` : undefined, picture: g?.topic ? `/card/tonight/${g.from?.username ?? '-'}` : undefined });
}

export default async function Page({ searchParams }: Props) {
  const ref = one((await searchParams).ref);
  const [en, fr] = await Promise.all([readTonight('en', ref), readTonight('fr', ref)]);
  return <TonightInvite games={{ en, fr }} />;
}
