'use client';

// Withdraw: the shared pay flow (pay-flow/pay-flow.tsx, 23 Dec 2026). The old 800-line page is in
// _unused/academix-web/payment-v1/withdraw-page.tsx.
import PayFlow from '../pay-flow/pay-flow';

export default function WithdrawPage() {
  return <PayFlow kind="withdraw" />;
}
