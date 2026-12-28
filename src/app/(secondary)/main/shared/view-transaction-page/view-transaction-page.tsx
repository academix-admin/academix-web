'use client';

import { useCallback } from 'react';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { Header } from '@academix-admin/header';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import PageLoading from '@/components/Skeleton/PageLoading';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useLanguage } from '@/context/LanguageContext';
import { useTheme } from '@/context/ThemeContext';
import { Coins, PictureCard } from '../../payment-stack/pay-flow/pay-card';
import { BankBadge, CopyButton, MethodIcon, money } from '../../payment-stack/payment-ui/payment-ui';
import { txCash, txFacts, type TxState } from '../../payment-stack/payment-ui/tx-words';
import { useTransaction } from './use-transaction';
import styles from './view-transaction-page.module.css';

const STATE: Record<TxState, string> = { done: 'tx_status_success', pending: 'tx_status_pending', returned: 'tx_status_returned', failed: 'tx_status_failed', cancelled: 'tx_status_cancelled', unknown: 'tx_status_unknown' };

/**
 * One payment (owner, 27 Dec 2026): what it was and what is happening to it in words, the coins that moved on the card every money page shares,
 * then only the facts that belong to it, with the account and its number on the page. One button, for what makes sense next.
 */
export default function ViewTransactionPage({ transactionId }: { transactionId: string }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_view_transaction'));
  const gone = useCallback(() => void nav.pop(), [nav]);
  const { x, failed, read, waiting, checking, said, check } = useTransaction(transactionId, lang, gone);
  const appBar = <Header title={t('transaction_text')} theme={theme} onBack={() => void nav.pop()} position="static" />;
  if (!x) return (
    <Scaffold appBar={appBar}>
      <div className={styles.page}>{failed ? <ErrorView text={t('error_occurred')} buttonText={t('try_again')} onButtonClick={() => void read()} /> : <PageLoading card rows={3} onRetry={() => void read()} />}</div>
    </Scaffold>
  );

  const f = txFacts(x), side = txCash(x), d = side?.account, dead = f.state === 'failed' || f.state === 'cancelled';
  const note = f.state === 'returned' ? 'tv_returned'
    : side ? (f.state === 'pending' ? (side.out ? 'tv_out_wait' : 'tv_in_wait') : dead ? (side.out ? 'tv_out_failed' : 'tv_in_failed') : null)
    : f.state === 'pending' && x.poolsId ? 'tv_game_wait' : null;
  const when = new Date(x.transactionCreatedAt).toLocaleString(lang, { day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit' });
  const number = d?.accountNumber || d?.phone, holder = [d?.fullname, d?.bankName ? null : d?.network].filter(Boolean).join(' · ');
  const hasAccount = !!(d?.bankName || number);
  const act: [string, () => void] | null = x.poolsId ? [t('vtx_see_quiz'), () => void nav.push('quiz_result_page', { poolsId: x.poolsId })]
    : side && dead && x.transactionType !== 'TransactionType.buy_in' ? [t('try_again'), () => void nav.push(side.out ? 'withdraw_page' : 'top_up_page')] : null;
  return (
    <Scaffold appBar={appBar}>
      <div className={styles.page}>
        <section className={styles.lead}>
          <header className={styles.words}><h2>{t(f.name)}</h2>{note && <p>{t(note)}</p>}</header>
          <PictureCard live>
            <span className={styles.state} data-state={f.state} role="status">{t(STATE[f.state])}</span>
            <div className={styles.moved} data-still={f.sign === 0}>
              <b>{f.sign > 0 ? '+' : f.sign < 0 ? '−' : ''}<Coins n={f.amount} size={44} /></b>
              <time dateTime={x.transactionCreatedAt}>{when}</time>
            </div>
          </PictureCard>
          {waiting && <div className={styles.check}>
            <button type="button" onClick={() => void check(true)} disabled={checking} aria-busy={checking}>{checking && <i aria-hidden="true" />}{t('tv_check')}</button>
            <span role="status">{said && t(said === 'still' ? 'tv_still' : 'tv_check_failed')}</span>
          </div>}
        </section>

        <section className={styles.facts}>
          {side && hasAccount && <div className={styles.account}>
            <small>{t(side.out ? 'payx_paid_to' : 'payx_paying_from')}</small>
            <div>
              {d?.bankName ? <BankBadge name={d.bankName} /> : <MethodIcon checker={side.checker} />}
              <span><b>{d?.bankName || side.way}</b>{number && <b className={styles.number}>{number}</b>}{holder && <span>{holder}</span>}</span>
              {number && <CopyButton value={number} />}
            </div>
          </div>}
          <dl>
            {side && <>
              {!hasAccount && side.way && <div><dt>{t('pa_s_way')}</dt><dd className={styles.way}><MethodIcon checker={side.checker} />{side.way}</dd></div>}
              <div><dt>{t(side.out ? (f.state === 'done' ? 'vtx_received' : 'payx_you_receive') : f.state === 'done' ? 'vtx_paid' : 'payx_you_pay')}</dt><dd>{money(side.currency, side.cash, lang)}</dd></div>
              <div><dt>{t('fee_text')}</dt><dd>{!side.fee ? t('am_no_fee') : side.out ? <Coins n={side.fee} size={17} /> : money(side.currency, side.fee, lang)}</dd></div>
              {side.rate > 0 && <div><dt>{t('rate_text')}</dt><dd>{t('wallet_rate_line', { cur: side.currency, rate: side.rate.toLocaleString(lang, { maximumFractionDigits: 4 }) })}</dd></div>}
            </>}
            <div><dt>{t('reference_text')}</dt><dd className={styles.reference}><span>{x.transactionSenderReference}</span><CopyButton value={x.transactionSenderReference} /></dd></div>
          </dl>
          <button type="button" className={styles.wrong} onClick={() => void nav.push('help_write', { about: transactionId })}>{t('tv_wrong')}</button>
        </section>
      </div>
      {act && <><FloatingActionSpacer /><FloatingAction label={act[0]} onClick={act[1]} align="center" wide /></>}
    </Scaffold>
  );
}
