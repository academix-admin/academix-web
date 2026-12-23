'use client';

// The payment flow's shared pieces (ACADEMIX_PLAN 5.4b, 23 Dec 2026): one look for top up, withdraw and add
// account, web and app alike (academix-app mirrors these in lib/features/payment/view/payment_ui.dart).
//  - MethodIcon / methodNote: a picture and one line for each way to pay, by the method's checker.
//  - BankBadge: a bank's initials on a colour of its own (Flutterwave's bank list has no logos).
//  - maskAccount: an account number shown as its last four digits.
//  - ChoiceRow: the row that opens a picker (icon, label over value, chevron), with its own loading and error.
//  - FinishTransfer / FinishUssd / FinishRedirect: what to do after Pay, drawn in the confirm sheet.

import { useEffect, useState, type ReactNode } from 'react';
import { useLanguage } from '@/context/LanguageContext';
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

export const Chevron = () => (
  <svg className={styles.chevron} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="m9 6 6 6-6 6" />
  </svg>
);

export const Check = () => (
  <svg className={styles.check} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="m5 12.5 4.5 4.5L19 7.5" />
  </svg>
);

/**
 * The row that opens a picker. `state` draws loading and error in the row itself, so the page never
 * flashes a page-wide spinner for one selector.
 */
export function ChoiceRow({ title, icon, label, value, note, placeholder, onClick, state = 'data', onRetry, disabled }: {
  title: string;
  icon?: ReactNode;
  label?: string;
  value?: string | null;
  note?: string | null;
  placeholder: string;
  onClick: () => void;
  state?: 'loading' | 'error' | 'data';
  onRetry?: () => void;
  disabled?: boolean;
}) {
  const { t } = useLanguage();
  return (
    <section className={styles.group}>
      <h2 className={styles.groupTitle}>{title}</h2>
      {state === 'loading' ? (
        <div className={`${styles.choiceRow} ${styles.choiceLoading}`} aria-busy="true">
          <span className={styles.skelIcon} /><span className={styles.skelLines}><span /><span /></span>
        </div>
      ) : state === 'error' ? (
        <div className={`${styles.choiceRow} ${styles.choiceError}`} role="alert">
          <span className={styles.choiceText}><span className={styles.choiceValue}>{t('payx_load_failed')}</span></span>
          {onRetry && <button type="button" className={styles.retryButton} onClick={onRetry}>{t('try_again')}</button>}
        </div>
      ) : (
        <button type="button" className={styles.choiceRow} onClick={onClick} disabled={disabled}>
          {icon}
          <span className={styles.choiceText}>
            {value ? (
              <>
                {label && <span className={styles.choiceLabel}>{label}</span>}
                <span className={styles.choiceValue}>{value}</span>
                {note && <span className={styles.choiceNote}>{note}</span>}
              </>
            ) : (
              <span className={styles.choicePlaceholder}>{placeholder}</span>
            )}
          </span>
          {!disabled && <Chevron />}
        </button>
      )}
    </section>
  );
}

/** A row inside a picker sheet. */
export function SheetRow({ icon, title, note, selected, onClick }: { icon: ReactNode; title: string; note?: string | null; selected?: boolean; onClick: () => void }) {
  return (
    <button type="button" className={`${styles.sheetRow} ${selected ? styles.sheetRowSelected : ''}`} onClick={onClick} aria-pressed={!!selected}>
      {icon}
      <span className={styles.choiceText}>
        <span className={styles.choiceValue}>{title}</span>
        {note && <span className={styles.choiceNote}>{note}</span>}
      </span>
      {selected && <Check />}
    </button>
  );
}

/** A small heading between groups of rows in a picker. */
export function SheetHeading({ text }: { text: string }) {
  return <div className={styles.sheetHeading} role="presentation">{text}</div>;
}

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

/** A group whose only content is "add one": a bordered row with the add mark, the action in accent. */
export function AddChoice({ title, text, note, onClick }: { title: string; text: string; note?: string; onClick: () => void }) {
  return (
    <section className={styles.group}>
      <h2 className={styles.groupTitle}>{title}</h2>
      <button type="button" className={styles.choiceRow} onClick={onClick}>
        <span className={styles.addIcon} aria-hidden="true">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round"><path d="M12 5v14M5 12h14" /></svg>
        </span>
        <span className={styles.choiceText}>
          <span className={`${styles.choiceValue} ${styles.accentText}`}>{text}</span>
          {note && <span className={styles.choiceNote}>{note}</span>}
        </span>
        <Chevron />
      </button>
    </section>
  );
}

/* ── After Pay ───────────────────────────────────────────────────────────── */

export const money = (cur: string, n: number) =>
  `${cur === 'NGN' ? '₦' : cur + ' '}${n.toLocaleString('en-NG', { minimumFractionDigits: n % 1 ? 2 : 0, maximumFractionDigits: 2 })}`;

function useCountdown(expire?: string | null) {
  const end = expire ? new Date(expire).getTime() : NaN;
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!Number.isFinite(end)) return;
    const id = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(id);
  }, [end]);
  if (!Number.isFinite(end)) return null;
  const left = Math.max(0, Math.floor((end - now) / 1000));
  return { left, text: `${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')}` };
}

/** Bank transfer into a one-time account: the number to copy, the exact amount, and the time left. */
export function FinishTransfer({ bank, account, amount, currency, expire, onDone }: {
  bank?: string | null; account?: string | null; amount: number; currency: string; expire?: string | null; onDone: () => void;
}) {
  const { t } = useLanguage();
  const left = useCountdown(expire);
  const expired = left?.left === 0;
  return (
    <div className={styles.finish}>
      <div className={styles.finishHead}>
        <MethodIcon checker="PaymentMethod.private_account" size="lg" />
        <h3 className={styles.finishTitle}>{t('payx_transfer_title', { amount: money(currency, amount) })}</h3>
        <p className={styles.finishLead}>{t('payx_transfer_lead')}</p>
      </div>

      <div className={styles.detailCard}>
        <div className={styles.detailRow}>
          <span className={styles.detailText}>
            <span className={styles.choiceLabel}>{t('payx_account_number')}</span>
            <span className={styles.bigNumber}>{account}</span>
          </span>
          {account && <CopyButton value={account} />}
        </div>
        <div className={styles.detailRow}>
          <span className={styles.detailText}>
            <span className={styles.choiceLabel}>{t('bank_text')}</span>
            <span className={styles.choiceValue}>{bank}</span>
          </span>
        </div>
        <div className={styles.detailRow}>
          <span className={styles.detailText}>
            <span className={styles.choiceLabel}>{t('payx_exact_amount')}</span>
            <span className={styles.choiceValue}>{money(currency, amount)}</span>
          </span>
          <CopyButton value={String(amount)} />
        </div>
      </div>

      {left && (
        <p className={`${styles.timer} ${expired ? styles.timerOver : ''}`} role="timer">
          {expired ? t('payx_transfer_expired') : t('payx_transfer_within', { time: left.text })}
        </p>
      )}
      <button type="button" className={styles.primary} onClick={onDone}>{t('payx_sent_it')}</button>
    </div>
  );
}

/** USSD: the code to dial, copy and dial buttons. */
export function FinishUssd({ instruction, amount, currency, onDone }: { instruction?: string | null; amount: number; currency: string; onDone: () => void }) {
  const { t } = useLanguage();
  const code = (instruction || '').match(/\*[\d*]+#/)?.[0] || instruction || '';
  return (
    <div className={styles.finish}>
      <div className={styles.finishHead}>
        <MethodIcon checker="PaymentMethod.ussd" size="lg" />
        <h3 className={styles.finishTitle}>{t('payx_ussd_title', { amount: money(currency, amount) })}</h3>
        <p className={styles.finishLead}>{t('payx_ussd_lead')}</p>
      </div>
      <div className={styles.detailCard}>
        <div className={styles.detailRow}>
          <span className={styles.detailText}>
            <span className={styles.choiceLabel}>{t('payx_dial_this')}</span>
            <span className={`${styles.bigNumber} ${styles.code}`}>{code}</span>
          </span>
          {code && <CopyButton value={code} />}
        </div>
      </div>
      <div className={styles.buttonRow}>
        {code && <a className={styles.secondary} href={`tel:${code.replace(/#/g, '%23')}`}>{t('payx_dial')}</a>}
        <button type="button" className={styles.primary} onClick={onDone}>{t('payx_done_dialling')}</button>
      </div>
    </div>
  );
}

/** A provider page (OPay, mobile money): open it from the tap itself so the browser allows the new tab. */
export function FinishRedirect({ link, methodName, checker, onDone }: { link: string; methodName: string; checker?: string | null; onDone: () => void }) {
  const { t } = useLanguage();
  const [opened, setOpened] = useState(false);
  return (
    <div className={styles.finish}>
      <div className={styles.finishHead}>
        <MethodIcon checker={checker} size="lg" />
        <h3 className={styles.finishTitle}>{t('payx_redirect_title', { method: methodName })}</h3>
        <p className={styles.finishLead}>{t('payx_redirect_lead')}</p>
      </div>
      <div className={styles.buttonRow}>
        <button type="button" className={opened ? styles.secondary : styles.primary}
          onClick={() => { window.open(link, '_blank', 'noopener,noreferrer'); setOpened(true); }}>
          {t('payx_open', { method: methodName })}
        </button>
        {opened && <button type="button" className={styles.primary} onClick={onDone}>{t('payx_paid_it')}</button>}
      </div>
    </div>
  );
}
