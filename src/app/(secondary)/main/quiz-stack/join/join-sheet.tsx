'use client';

import { BottomViewer } from '@academix-admin/bottom-viewer';
import { DialogViewer } from '@academix-admin/dialog-viewer';
import { useLanguage } from '@/context/LanguageContext';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import DialogCancel from '@/components/DialogCancel';
import { dialogLayout } from '@/styles/dialog-layout';
import type { JoinController, JoinFix } from './use-join-game';
import styles from './join-sheet.module.css';

const FIX_LABEL: Record<JoinFix, string> = { ok: 'ok_text', retry: 'try_again', pin: 'try_again', setPin: 'qc_set_pin', topUp: 'qc_top_up' };

/** Confirming an entry, and what to do when it does not go through. One sheet for every way into a game. */
export default function JoinSheet({ join }: { join: JoinController }) {
  const { t, lang } = useLanguage();
  const { game, problem, money, sending } = join;
  const amount = (n: number) => Number(n).toLocaleString(lang, { maximumFractionDigits: 2 });

  const free = money.price <= 0;
  return (
    <>
      {game && (
        <BottomViewer
          ref={join.sheet.ref}
          historyRoute="join-game"
          id={join.sheet.id}
          isOpen={join.sheet.isOpen}
          onClose={join.sheet.close}
          cancelButton={{ position: 'right', onClick: join.sheet.close, view: <DialogCancel /> }}
          layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '560px', maxHeight: '88dvh' }}
          closeThreshold={0.2}
          zIndex={1000}
        >
          <div className={styles.sheet}>
            <h3 className={styles.title}>{t('qc_pay_title')}</h3>
            <p className={styles.amount}>{free ? t('qz_free') : <><CurrencySymbol /> {amount(money.price)}</>}</p>
            <dl className={styles.facts}>
              <div><dt>{t('topic_text')}</dt><dd>{game.topic}</dd></div>
              <div><dt>{t('qc_way')}</dt><dd>{game.challenge.gameModeModel?.gameModeChecker === 'GameMode.1v1' ? t('qz_mode_1v1') : t('qz_mode_group')}</dd></div>
            </dl>

            {!free && (
              <>
                <h4 className={styles.sub}>{t('qc_pay_with')}</h4>
                <div className={styles.method}>
                  <span className={styles.words}>
                    <span className={styles.name}>{t('pcr_title')}</span>
                    <span className={styles.note}>
                      {money.credit?.autoUse === false
                        ? t('pcr_sheet_off')
                        : money.split.credit > 0 ? t('pcr_pays', { amount: amount(money.split.credit), balance: amount(money.credit?.balance ?? 0) }) : t('pcr_sheet_none')}
                    </span>
                  </span>
                  <button type="button" className={styles.quiet} onClick={join.playCredit} disabled={sending}>{t('pcr_manage')}</button>
                </div>
                <div className={styles.method}>
                  <span className={styles.words}>
                    <span className={styles.name}>{t('qc_wallet')}</span>
                    <span className={money.short > 0 ? `${styles.note} ${styles.short}` : styles.note}>
                      {!money.known
                        ? t('jn_checking_balance')
                        : money.short > 0
                          ? t('qc_wallet_short', { balance: amount(money.balance) })
                          : t('qc_wallet_pays', { amount: amount(money.split.balance), balance: amount(money.balance) })}
                    </span>
                  </span>
                </div>
              </>
            )}

            {/* Short of coins, the one button tops up what is missing, then comes back here. */}
            {money.short > 0 ? (
              <button type="button" className={styles.primary} onClick={join.topUp} disabled={sending}>{t('jn_top_up_short', { amount: amount(money.short) })}</button>
            ) : (
              <button type="button" className={styles.primary} onClick={join.pay} disabled={sending || !money.known} aria-busy={sending}>
                {sending ? <span className={styles.spinner} aria-label={t('jn_joining')} /> : free ? t('qc_join_free') : t('qc_pay', { amount: amount(money.price) })}
              </button>
            )}
            <p className={styles.foot} role="status">{sending && join.slow ? t('jn_slow') : t('jn_pay_note')}</p>
          </div>
        </BottomViewer>
      )}

      <DialogViewer
        id="join-game-problem"
        historyRoute="join-game-problem"
        isOpen={problem !== null}
        title={t(problem?.pin ? 'jn_pin_title' : 'qj_title')}
        message={problem?.text ?? ''}
        onClose={join.dismissProblem}
        buttons={[
          ...(problem && problem.fix !== 'ok' ? [{ text: t('cancel_text'), variant: 'secondary' as const, onClick: join.dismissProblem }] : []),
          { text: t(FIX_LABEL[problem?.fix ?? 'ok']), variant: 'primary' as const, onClick: join.fix },
        ]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </>
  );
}
