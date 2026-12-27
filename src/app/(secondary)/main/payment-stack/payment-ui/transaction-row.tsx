import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { useLanguage } from '@/context/LanguageContext';
import type { TransactionModel } from '@/models/transaction-model';
import { txFacts, type TxPicture, type TxState } from './tx-words';
import styles from './transaction-row.module.css';

const PATH: Record<TxPicture, string> = {
  top_up: 'M19 13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z',
  withdraw: 'M4 12l1.41 1.41L11 7.83V20h2V7.83l5.58 5.59L20 12l-8-8-8 8z',
  entry: 'M8 5v14l11-7z',
  earned: 'M19 5h-2V3H7v2H5c-1.1 0-2 .9-2 2v1c0 2.55 1.92 4.63 4.39 4.94.63 1.5 1.98 2.63 3.61 2.96V19H7v2h10v-2h-4v-3.1c1.63-.33 2.98-1.46 3.61-2.96C19.08 12.63 21 10.55 21 8V7c0-1.1-.9-2-2-2zM5 8V7h2v3.82C5.84 10.4 5 9.3 5 8zm14 0c0 1.3-.84 2.4-2 2.82V7h2v1z',
  given: 'M20 6h-2.18c.11-.31.18-.65.18-1a3 3 0 0 0-5.5-1.65l-.5.67-.5-.68A3 3 0 0 0 6 5c0 .35.07.69.18 1H4c-1.1 0-2 .9-2 2v11c0 1.1.9 2 2 2h16c1.1 0 2-.9 2-2V8c0-1.1-.9-2-2-2zm-5-2a1 1 0 1 1 0 2 1 1 0 0 1 0-2zM9 4a1 1 0 1 1 0 2 1 1 0 0 1 0-2zm11 15H4v-2h16v2zm0-5H4V8h5.08L7 10.83 8.62 12 12 7.4l3.38 4.6L17 10.83 14.92 8H20v6z',
  spent: 'M18 11v2h4v-2h-4zm-2 6.61c.96.71 2.21 1.65 3.2 2.39.4-.53.8-1.07 1.2-1.6-.99-.74-2.24-1.68-3.2-2.4-.4.54-.8 1.08-1.2 1.61zM20.4 5.6c-.4-.53-.8-1.07-1.2-1.6-.99.74-2.24 1.68-3.2 2.4.4.53.8 1.07 1.2 1.6.96-.72 2.21-1.65 3.2-2.4zM4 9c-1.1 0-2 .9-2 2v2c0 1.1.9 2 2 2h1v4h2v-4h1l5 3V6L8 9H4zm11.5 3c0-1.33-.58-2.53-1.5-3.35v6.69c.92-.81 1.5-2.01 1.5-3.34z',
};
const STATE: Partial<Record<TxState, string>> = { pending: 'tx_status_pending', returned: 'tx_status_returned', failed: 'tx_status_failed', cancelled: 'tx_status_cancelled', unknown: 'tx_status_unknown' };

/** One transaction: what it was, when (and through what), and the amount signed. A status is said only when it did not simply go through. */
export default function TransactionRow({ transaction, dated = false, onClick }: { transaction: TransactionModel; dated?: boolean; onClick: () => void }) {
  const { t, lang } = useLanguage();
  const x = txFacts(transaction), at = new Date(transaction.transactionCreatedAt), state = STATE[x.state];
  const when = at.toLocaleString(lang, { hour: 'numeric', minute: '2-digit', ...(dated ? { day: 'numeric', month: 'short' } : {}) });
  return (
    <button type="button" className={styles.row} data-state={x.state} data-way={x.sign > 0 ? 'in' : 'out'} onClick={onClick}>
      <span className={styles.icon} data-kind={x.picture} aria-hidden="true"><svg viewBox="0 0 24 24" fill="currentColor"><path d={PATH[x.picture]} /></svg></span>
      <span className={styles.words}><b>{t(x.name)}</b><span>{[when, x.via].filter(Boolean).join(' · ')}</span></span>
      <span className={styles.end}>
        <b>{x.sign > 0 ? '+' : x.sign < 0 ? '−' : ''}<CurrencySymbol size={15} />{x.amount.toLocaleString(lang, { maximumFractionDigits: 2 })}</b>
        {state && <span>{t(state)}</span>}
      </span>
    </button>
  );
}
