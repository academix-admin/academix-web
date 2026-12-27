import { useEffect, useState } from 'react';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useLanguage } from '@/context/LanguageContext';
import type { PaymentCompletionData } from '@/models/completion-data';
import { BankBadge, CopyButton, MethodIcon, money } from '../payment-ui/payment-ui';
import { Coins, PictureCard } from './pay-card';
import styles from './pay-flow.module.css';

export type Finish = { mode: 'banktransfer' | 'ussd' | 'redirect'; data: PaymentCompletionData; transactionId: string; total: number; currency: string; coins: number; way: string; checker: string };

/** The time left on a one-time account, from the clock on the wall. */
function useTimeLeft(expire?: string | null) {
  const end = expire ? new Date(expire).getTime() : NaN, [now, setNow] = useState(() => Date.now());
  useEffect(() => { if (!Number.isFinite(end)) return; const id = setInterval(() => setNow(Date.now()), 1000); return () => clearInterval(id); }, [end]);
  if (!Number.isFinite(end)) return null;
  const left = Math.max(0, Math.floor((end - now) / 1000));
  return { over: left === 0, text: `${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')}` };
}

/** What is left for the person to do after their PIN, on a page of its own: it can't be swiped away with the account number on it. */
export default function PayFinish({ finish: f, arrived, onDone, onAgain }: { finish: Finish; arrived: boolean; onDone: () => void; onAgain: () => void }) {
  const { t, lang } = useLanguage();
  const time = useTimeLeft(f.mode === 'banktransfer' ? f.data.expire : null), over = !!time?.over && !arrived;
  const [opened, setOpened] = useState(false);
  const amount = Number(f.data.amount ?? f.total), cash = money(f.currency, amount, lang);
  const code = (f.data.code || '').match(/\*[\d*]+#/)?.[0] || f.data.code || '';
  const open = () => { window.open(f.data.link!, '_blank', 'noopener,noreferrer'); setOpened(true); };
  const quiet = (label: string, run: () => void) => <button type="button" className={styles.quiet} onClick={run}>{label}</button>;

  if (arrived) return (
    <div className={styles.finish}>
      <h2>{t('am_in')}</h2>
      <PictureCard live><p className={styles.arrived}><Coins n={f.coins} size={52} /></p></PictureCard>
      <FloatingActionSpacer /><FloatingAction label={t('steps_done')} onClick={onDone} align="center" wide />
    </div>
  );
  return (
    <div className={styles.finish}>
      {f.mode === 'banktransfer' && <>
        <h2>{t('payx_transfer_title', { amount: cash })}</h2><p>{t(over ? 'payx_transfer_expired' : 'payx_transfer_lead')}</p>
        <PictureCard live>
          {time && <span className={styles.time} data-over={over} role="timer">{over ? t('am_over') : t('payx_transfer_within', { time: time.text })}</span>}
          <div className={styles.cardWords}>
            <span className={styles.cardBank}><BankBadge name={f.data.bank} size="sm" />{f.data.bank}</span>
            <div className={styles.copyLine}><b>{f.data.account}</b>{f.data.account && !over && <CopyButton value={f.data.account} />}</div>
          </div>
        </PictureCard>
        <div className={styles.exact}><span>{t('payx_exact_amount')}<b>{cash}</b></span><CopyButton value={String(amount)} /></div>
        {over && quiet(t('payx_sent_it'), onDone)}
      </>}
      {f.mode === 'ussd' && <>
        <h2>{t('payx_ussd_title', { amount: cash })}</h2><p>{t('payx_ussd_lead')}</p>
        <PictureCard live><div className={styles.cardWords}><span className={styles.cardBank}>{t('payx_dial_this')}</span><div className={styles.copyLine}><b className={styles.code}>{code}</b>{code && <CopyButton value={code} />}</div></div></PictureCard>
        {code && <a className={styles.quiet} href={`tel:${code.replace(/#/g, '%23')}`}>{t('payx_dial')}</a>}
      </>}
      {f.mode === 'redirect' && <>
        <h2>{t('payx_redirect_title', { method: f.way })}</h2><p>{t('payx_redirect_lead')}</p>
        <PictureCard live><div className={styles.cardWords}><span className={styles.cardBank}><MethodIcon checker={f.checker} />{f.way}</span><b className={styles.bigSum}>{cash}</b></div></PictureCard>
        {opened && quiet(t('payx_open', { method: f.way }), open)}
      </>}
      <FloatingActionSpacer />
      <FloatingAction align="center" wide onClick={over ? onAgain : f.mode === 'redirect' && !opened ? open : onDone}
        label={over ? t('am_again') : f.mode === 'banktransfer' ? t('payx_sent_it') : f.mode === 'ussd' ? t('payx_done_dialling') : opened ? t('payx_paid_it') : t('payx_open', { method: f.way })} />
    </div>
  );
}
