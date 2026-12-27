'use client';

// The payment flow's shared pieces (ACADEMIX_PLAN 5.4b, 23 Dec 2026): one look for top up, withdraw and add
// account, web and app alike (academix-app mirrors these in lib/features/payment/view/payment_ui.dart).
//  - MethodIcon / methodNote: a picture and one line for each way to pay, by the method's checker.
//  - BankBadge: a bank's initials on a colour of its own (Flutterwave's bank list has no logos).
//  - maskAccount: an account number shown as its last four digits.
//  - describeProfile: how a saved account reads, whatever way it is for.

import { useEffect, useState, type ReactNode } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import type { PaymentProfileModel } from '@/models/payment-profile-model';
import styles from './payment-ui.module.css';

/* ── Methods ─────────────────────────────────────────────────────────────── */

const ICONS: Record<string, ReactNode> = {
  bank: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M3 10 12 4l9 6" /><path d="M5 10v8M9.5 10v8M14.5 10v8M19 10v8" /><path d="M3 20h18" />
    </svg>
  ),
  ussd: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" aria-hidden="true">
      <rect x="6" y="2.5" width="12" height="19" rx="2.5" />
      <path d="M9.5 8h.01M12 8h.01M14.5 8h.01M9.5 11h.01M12 11h.01M14.5 11h.01M9.5 14h.01M12 14h.01M14.5 14h.01" strokeWidth="2.4" />
      <path d="M10.5 18h3" />
    </svg>
  ),
  wallet: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M4 7.5A2.5 2.5 0 0 1 6.5 5H18v3" /><rect x="4" y="8" width="16" height="11" rx="2.5" /><path d="M16 13.5h.01" strokeWidth="2.6" />
    </svg>
  ),
  phone: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" aria-hidden="true">
      <rect x="6.5" y="2.5" width="11" height="19" rx="2.5" /><path d="M10.5 18.5h3" />
    </svg>
  ),
  card: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" aria-hidden="true">
      <rect x="3" y="5.5" width="18" height="13" rx="2.5" /><path d="M3 10h18M7 15h3" />
    </svg>
  ),
};

const ICON_FOR: Record<string, string> = {
  'PaymentMethod.private_account': 'bank',
  'PaymentMethod.bank_transfer': 'bank',
  'PaymentMethod.ussd': 'ussd',
  'PaymentMethod.opay': 'wallet',
  'PaymentMethod.mobile_money': 'phone',
};

export function MethodIcon({ checker, size = 'md' }: { checker?: string | null; size?: 'md' | 'lg' }) {
  return (
    <span className={`${styles.methodIcon} ${size === 'lg' ? styles.methodIconLg : ''}`}>
      {ICONS[ICON_FOR[checker || ''] || 'card']}
    </span>
  );
}

/** One line under a method's name: what the person will do. */
export function methodNote(checker: string | null | undefined, t: (k: string) => string): string {
  switch (checker) {
    case 'PaymentMethod.private_account': return t('payx_note_private_account');
    case 'PaymentMethod.ussd': return t('payx_note_ussd');
    case 'PaymentMethod.opay': return t('payx_note_opay');
    case 'PaymentMethod.bank_transfer': return t('payx_note_bank_account');
    case 'PaymentMethod.mobile_money': return t('payx_note_mobile_money');
    default: return '';
  }
}

/** Methods that need nothing from the person: the app gets or creates their account itself. */
export const NO_DETAILS_METHODS = new Set([
  'PaymentMethod.private_account',
  'PaymentMethod.opay',
  'PaymentMethod.e_naira',
  'PaymentMethod.direct_debit',
]);

/** The profile_data each no-details method saves with (submit_or_update_user_profile). */
export const NO_DETAILS_DATA: Record<string, Record<string, boolean>> = {
  'PaymentMethod.private_account': { private_account: true },
  'PaymentMethod.opay': { opay: true },
  'PaymentMethod.e_naira': { e_naira: true },
  'PaymentMethod.direct_debit': { direct_debit: true },
};

/* ── Banks and accounts ──────────────────────────────────────────────────── */

export function bankInitials(name: string): string {
  const words = name.replace(/\(.*?\)/g, ' ').split(/[^A-Za-z0-9]+/).filter((w) => w && !/^(of|and|the|plc|limited|ltd|bank|mfb|microfinance)$/i.test(w));
  const pick = words.length ? words : name.split(/\s+/).filter(Boolean);
  return ((pick[0]?.[0] ?? '') + (pick[1]?.[0] ?? '')).toUpperCase() || '?';
}

export function BankBadge({ name, size = 'md' }: { name?: string | null; size?: 'sm' | 'md' }) {
  const label = name || '';
  let h = 0;
  for (let i = 0; i < label.length; i++) h = (h * 31 + label.charCodeAt(i)) % 360;
  return (
    <span className={`${styles.bankBadge} ${size === 'sm' ? styles.bankBadgeSm : ''}`} style={{ ['--badge-h' as string]: String(h) }} aria-hidden="true">
      {bankInitials(label)}
    </span>
  );
}

export const maskAccount = (n?: string | null) => (n ? `•••• ${String(n).slice(-4)}` : '');

/** How an account reads: its title, a second line, and its picture. */
export function describeProfile(p: PaymentProfileModel, methodType: string, t: (k: string) => string): { title: string; note: string | null; icon: ReactNode } {
  const d = p.paymentDetails;
  switch (methodType) {
    case 'PaymentMethod.bank_transfer':
      return { title: [d?.bankName, maskAccount(d?.accountNumber)].filter(Boolean).join('  '), note: d?.fullname || null, icon: <BankBadge name={d?.bankName} /> };
    case 'PaymentMethod.ussd':
      return { title: d?.bankName || t('error_text'), note: t('payx_note_ussd_bank'), icon: <BankBadge name={d?.bankName} /> };
    case 'PaymentMethod.mobile_money':
      return { title: d?.phone || t('error_text'), note: d?.network || null, icon: <MethodIcon checker={methodType} /> };
    default:
      return { title: t('payx_your_account'), note: null, icon: <MethodIcon checker={methodType} /> };
  }
}

/* ── Small parts ─────────────────────────────────────────────────────────── */

export function CopyButton({ value, label }: { value: string; label?: string }) {
  const { t } = useLanguage();
  const [done, setDone] = useState(false);
  useEffect(() => { if (!done) return; const id = setTimeout(() => setDone(false), 1800); return () => clearTimeout(id); }, [done]);
  const copy = async () => {
    try { await navigator.clipboard.writeText(value); setDone(true); }
    catch { /* the value stays on screen, selectable */ }
  };
  return (
    <button type="button" className={`${styles.copyButton} ${done ? styles.copyDone : ''}`} onClick={copy} aria-live="polite">
      {done ? t('payx_copied') : (label || t('payx_copy'))}
    </button>
  );
}

export const Check = () => (
  <svg className={styles.check} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="m5 12.5 4.5 4.5L19 7.5" />
  </svg>
);

/** "Add a bank account" at the top of a picker: adding comes before the list, not after a failed search. */
export function AddRow({ text, onClick }: { text: string; onClick: () => void }) {
  return (
    <button type="button" className={styles.addRow} onClick={onClick}>
      <span className={styles.addIcon} aria-hidden="true">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round"><path d="M12 5v14M5 12h14" /></svg>
      </span>
      <span className={styles.choiceValue}>{text}</span>
    </button>
  );
}

/* ── Money ───────────────────────────────────────────────────────────────── */

export const money = (cur: string, n: number, lang = 'en-NG') =>
  `${cur === 'NGN' ? '₦' : cur + ' '}${n.toLocaleString(lang, { minimumFractionDigits: n % 1 ? 2 : 0, maximumFractionDigits: 2 })}`;

