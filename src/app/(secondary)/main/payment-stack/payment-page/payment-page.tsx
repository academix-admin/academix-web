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
import { useComponentState } from '@/hooks/use-component-state';
import NoResultsView from '@/components/NoResultsView/NoResultsView';

export default function PaymentPage() {
  const nav = useNav();
  const { theme } = useTheme();
  const { t } = useLanguage();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_payment'));

    const { handleStateChange } = useComponentState();

    // Each section shows its own shape while it loads, and its own message if it fails.
  return (
    <TabScaffold frameClassName={styles.mainContainer} title={<PaymentTitle onStateChange={(state) => handleStateChange('paymentTitle', state)}/>}>

     {/* On a laptop: the balance and actions on the left, the transactions beside them. */}
     <div className={cols.cols}>
       <div className={cols.lead}>
         <UserBalance onStateChange={(state) => handleStateChange('userBalance', state)}/>
         <PaymentAction onStateChange={(state) => handleStateChange('paymentAction', state)}/>
       </div>
       <div className={cols.rest}>
         <PaymentTransactions onStateChange={(state) => handleStateChange('paymentTransactions', state)}/>
       </div>
     </div>


    </TabScaffold>
  );
}