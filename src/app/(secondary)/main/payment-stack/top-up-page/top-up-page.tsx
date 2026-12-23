'use client';

// Top up: the shared pay flow (pay-flow/pay-flow.tsx, 23 Dec 2026). The old 800-line page is in
// _unused/academix-web/payment-v1/top-up-page.tsx.
import PayFlow from '../pay-flow/pay-flow';

export default function TopUpPage() {
  return <PayFlow kind="top_up" />;
}
