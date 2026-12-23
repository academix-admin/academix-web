import type { Metadata } from 'next';
import ConsentPage from './ConsentPage';

export const metadata: Metadata = {
  title: 'Approve an Academix account | Academix',
  robots: { index: false, follow: false },
};

export default async function Page({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  return <ConsentPage token={token} />;
}
