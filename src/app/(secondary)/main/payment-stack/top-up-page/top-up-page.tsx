'use client';

// Top up: the shared pay flow (pay-flow/pay-flow.tsx, 23 Dec 2026). The old 800-line page is in
// _unused/academix-web/payment-v1/top-up-page.tsx.
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import PaidSoon from '@/components/PaidSoon/PaidSoon';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { useOpen } from '@/lib/stacks/open-stack';
import PayFlow from '../pay-flow/pay-flow';

/** Reached by an old link while adding money is shut. */
function Shut() {
  const { theme } = useTheme(), { t } = useLanguage(), nav = useNav();
  return <Scaffold appBar={<Header title={t('top_up_text')} theme={theme} onBack={() => void nav.pop()} position="static" />}><div style={{ maxWidth: 720, margin: '0 auto', padding: 16 }}><PaidSoon /></div></Scaffold>;
}

export default function TopUpPage() {
  const { add, games } = useOpen();
  return add || games ? <PayFlow kind="top_up" /> : <Shut />;
}
