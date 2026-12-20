'use client';

import TabScaffold from '@/components/TabScaffold/TabScaffold';
import { useEffect, useState, useCallback, useRef, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './payment-page.module.css';
import cols from '@/styles/page-columns.module.css';
import Link from 'next/link';
import CachedLottie from '@/components/CachedLottie';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useNav } from "@academix-admin/navigation-stack";
import PaymentTitle from './payment-title/payment-title'
import UserBalance from './user-balance/user-balance'
import PaymentAction from './payment-action/payment-action'
import PaymentTransactions from './payment-transactions/payment-transactions'
import { useComponentState, ComponentStateProps, getComponentStatus, useSettledReveal } from '@/hooks/use-component-state';
import LoadingView from '@/components/LoadingView/LoadingView'
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';

export default function PaymentPage() {
  const nav = useNav();
  const { theme } = useTheme();
  const { t } = useLanguage();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_payment'));

    const { compState, handleStateChange, getComponentState, resetComponentState, retryToken, retry } = useComponentState();

    const { loadedCount, errorCount, noneCount, loadingCount } = useMemo(
      () => getComponentStatus(compState),
      [compState]
    );

    // we have an error but not all loaded yet
    // Page-level error ONLY on total failure (nothing loaded) — never stack an error over loaded content.
    const error = loadedCount === 0 && errorCount > 0;

    // Title/balance/action show immediately; the transactions list stays mounted (fetching)
    // but hidden until loads settle, then reveals — no empty-then-fill on a cold start.
    const revealed = useSettledReveal(loadedCount);

  return (
    <TabScaffold frameClassName={styles.mainContainer} title={<PaymentTitle onStateChange={(state) => handleStateChange('paymentTitle', state)}/>}>

     {/* On a laptop: the balance and actions on the left, the transactions beside them. */}
     <div className={cols.cols}>
       <div className={cols.lead}>
         <UserBalance onStateChange={(state) => handleStateChange('userBalance', state)}/>
         <PaymentAction onStateChange={(state) => handleStateChange('paymentAction', state)}/>
       </div>
       <div className={cols.rest}>
         <div key={retryToken} style={{ display: revealed ? 'contents' : 'none' }}>
           <PaymentTransactions onStateChange={(state) => handleStateChange('paymentTransactions', state)}/>
         </div>
       </div>
     </div>

           <div>
           {revealed && error && (<ErrorView text={t('error_occurred')} buttonText={t('try_again')} onButtonClick={retry} />)}
                 {!revealed && (<LoadingView />)}
           </div>

    </TabScaffold>
  );
}