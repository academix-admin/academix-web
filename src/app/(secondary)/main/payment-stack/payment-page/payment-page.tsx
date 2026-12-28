'use client';

import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { InfoIcon } from '@/components/HeaderIcons/HeaderIcons';
import { BusinessIcon, MailIcon } from '@/components/Icons/Icons';
import PaidSoon from '@/components/PaidSoon/PaidSoon';
import { useOpen } from '@/lib/stacks/open-stack';
import cols from '@/styles/page-columns.module.css';
import MoneyCard from './money-card';
import MoneyHistory from './money-history';
import styles from './payment-page.module.css';

/**
 * Payment (owner, 27 Dec 2026): what you have on one bright card with the two things people come for, the rest as two tiles, then
 * everything that came in and went out, by day. On a laptop the history stands beside the card.
 */
export default function PaymentPage() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  const open = useOpen();
  nav.title(t('page_title_payment'));
  return (
    <Scaffold appBar={<div className={cols.appBar}><Header variant="title" theme={theme} title={t('page_title_payment')} actions={[{ icon: <InfoIcon />, onClick: () => void nav.push('rates_page'), ariaLabel: t('page_title_rates') }]} /></div>}>
      <div className={styles.page}>
        <div className={cols.cols}>
          <div className={cols.lead}>
            <MoneyCard />
            <PaidSoon />
            <div className={styles.tiles}>
              {(open.add || open.out) && <button type="button" className={styles.tile} onClick={() => void nav.push('new_profile', { scopeKey: 'new-profile-flow' })}><BusinessIcon /><b>{t('pm_account')}</b><span>{t('pm_account_note')}</span></button>}
              <button type="button" className={styles.tile} onClick={() => void nav.push('statements_page')}><MailIcon /><b>{t('statements_text')}</b><span>{t('pm_statement_note')}</span></button>
            </div>
          </div>
          <div className={cols.rest}><MoneyHistory /></div>
        </div>
      </div>
    </Scaffold>
  );
}
