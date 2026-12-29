import type { Metadata } from 'next';
import { pageMeta } from '@/lib/seo';
import SignUp from './SignUp';

/** /signup, and /signup?invite=<username>: an invite says who it is from, so the link in a chat is a friend's and not an advert's. */
type Props = { searchParams: Promise<{ invite?: string | string[] }> };

export async function generateMetadata({ searchParams }: Props): Promise<Metadata> {
  const { invite } = await searchParams, who = /^@?([A-Za-z0-9_.]{2,30})$/.exec((Array.isArray(invite) ? invite[0] : invite) ?? '')?.[1];
  const title = 'Sign up', path = '/signup';
  return pageMeta(who
    ? { title, shareTitle: `@${who} invited you to Academix`, description: 'Quizzes on what you know. Play free, and with your friends.', path, link: `${path}?invite=${who}` }
    : { title, description: 'Quizzes on what you know. Play free, and with your friends.', path });
}

export default function Page() {
  return <SignUp />;
}
