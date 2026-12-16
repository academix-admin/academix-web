'use client';

import { useState, useEffect, useRef, useCallback, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import styles from './payment-wallet.module.css';
import { TextInput } from '@academix-admin/forms';
import { useNav } from "@academix-admin/navigation-stack";
import { useUserData } from '@/lib/stacks/user-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserData } from '@/models/user-data';
import { BackendBuyPaymentWalletModel } from '@/models/payment-wallet-model';
import { BackendSellPaymentWalletModel } from '@/models/payment-wallet-model';
import { PaymentWalletModel } from '@/models/payment-wallet-model';
import { PaginateModel } from '@/models/paginate-model';
import { SelectionViewer, useSelectionController } from "@academix-admin/selection-viewer";
import LoadingView from '@/components/LoadingView/LoadingView';
import type { ComponentStateProps } from '@/hooks/use-component-state';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import DialogCancel from '@/components/DialogCancel';
import { usePaymentWalletModel } from '@/lib/stacks/payment-wallet-stack';

interface PaymentWalletProps {
  profileType: string;
  onWalletData: (walletModel: PaymentWalletModel) => void;
  onWalletAmount?: (walletAmount: number) => void;
  entryMode?: boolean;
  paymentWalletId?: string | null;
  modify?: boolean;
  scopeKey?: string;
}

interface WalletItemProps {
  onClick: () => void;
  wallet: PaymentWalletModel;
  isSelected?: boolean;
}

const WalletItem = ({ onClick, wallet, isSelected }: WalletItemProps) => {
  const { theme, applyTheme } = useTheme();

  const getInitials = (text: string): string => {
    const words = text.trim().split(' ');
    if (words.length === 1) return words[0][0].toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  };

  return (
    <div
      className={`${applyTheme(styles, 'walletItem')} ${isSelected ? styles.selected : ''}`}
      onClick={onClick}
      aria-label={`Select ${wallet.paymentWalletIdentity}`}
      role="button"
      tabIndex={0}
    >
      <div className={styles.walletItemImage}>
        {wallet.paymentWalletImage ? (
          <img src={wallet.paymentWalletImage} alt={wallet.paymentWalletIdentity} />
        ) : (
          <div className={styles.walletInitials}>{getInitials(wallet.paymentWalletIdentity)}</div>
        )}
      </div>
      <div className={styles.walletItemInfo}>
        <div className={styles.walletItemCurrency}>{wallet.paymentWalletCurrency}</div>
        <div className={styles.walletItemName}>{wallet.paymentWalletIdentity}</div>
      </div>
      {isSelected && (
        <div className={styles.walletItemCheckmark}>
          <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
            <path d="M9 16.17L4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z"/>
          </svg>
        </div>
      )}
    </div>
  );
};

export default function PaymentWallet({ profileType, onWalletData, onWalletAmount, entryMode = false, paymentWalletId, modify = true, scopeKey = 'payment_flow', onStateChange, retryToken }: PaymentWalletProps & ComponentStateProps & { retryToken?: number }) {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const { userData } = useUserData();
  const [paymentAmount, setPaymentAmount] = useState(0);
  const [walletAmount, setWalletAmount] = useState('');
  const [academixAmount, setAcademixAmount] = useState('');
  const [paymentSwitch, setPaymentSwitch] = useState<'wallet' | 'academix'>('wallet');
  const [isFocused, setIsFocused] = useState(false);
  const walletInputRef = useRef<HTMLInputElement>(null);
  const academixInputRef = useRef<HTMLInputElement>(null);

  const [paginateModel, setPaginateModel] = useState<PaginateModel>(new PaginateModel());
  const [walletData, setWalletData] = useState<PaymentWalletModel | null>(null);
  const [userWalletState, setUserWalletState] = useState<'initial' | 'loading' | 'data' | 'error'>('initial');

  // Report upward so the PAGE owns a single aggregate state, matching home-page. This component
  // used to render its own LoadingView/ErrorView in the page flow while its three siblings
  // rendered nothing, so the user saw this block appear and disappear alongside the page's own
  // states — read as loading/error flickering.
  useEffect(() => {
    onStateChange?.(userWalletState === 'initial' ? 'none' : userWalletState);
  }, [userWalletState, onStateChange]);

  const academixPaymentWallet = new PaymentWalletModel(
    'PaymentType.buy',
    {
      payment_wallet_id: "",
      sort_created_id: "",
      payment_wallet_buy_min: 0,
      payment_wallet_buy_rate: 0,
      payment_wallet_currency: "ADC",
      payment_wallet_identity: "Academix Coin",
      payment_wallet_buy_rate_type: "",
      payment_wallet_buy_fee: 0,
      payment_wallet_buy_fee_flat: 0,
      payment_wallet_image: "",
    }
  );

  const [walletSelectId, walletSelectController, walletSelectIsOpen, walletSelectionState] = useSelectionController();
  const [searchWalletQuery, setWalletQuery] = useState('');

  const [walletsModel, demandPaymentWalletModel, setPaymentWalletModel, { isHydrated }] = usePaymentWalletModel(lang, scopeKey);

  useEffect(() => {
    if(!walletData)return;
     onWalletData(walletData);
     if(onWalletAmount)onWalletAmount(Number(walletAmount) || 0);
  }, [walletAmount, walletData]);

  useEffect(() => {
    if(!isHydrated)return;
    if(walletsModel.length === 0 && paymentWalletId){loadWallets(); return;}
    const getWallet = walletsModel.find((e) => e.paymentWalletId === paymentWalletId);
    if (getWallet) {
      setWalletData(getWallet);
      setUserWalletState('data');
    }
  }, [walletsModel, paymentWalletId, isHydrated]);

  const handleUserTopUpWallet = useCallback(async () => {
    if (!userData || userWalletState === 'loading' || !!walletData) return;

    try {
      setUserWalletState('loading');

      if (!userData.countryTable) {
        console.error("[UserTopUpWallet] error: countryTable is null");
        setUserWalletState('error');
        return;
      }

      const { data, error } = await supabaseBrowser.rpc(profileType === 'ProfileType.buy' ? "fetch_user_top_up_wallet" : "fetch_user_withdraw_wallets", {
        p_locale: lang,
        p_country_id: userData.countryTable.countryId
      });

      if (error) {
        console.error("[UserTopUpWallet] error:", error);
        setUserWalletState('error');
        return;
      }

      if (data) {
        const wallet = new PaymentWalletModel(profileType === 'ProfileType.buy' ? 'PaymentType.buy' : 'PaymentType.sell', data);
        if((paymentWalletId && paymentWalletId === wallet.paymentWalletId) || !paymentWalletId)setWalletData(wallet);
        setUserWalletState('data');
      } else {
        setUserWalletState('error');
      }
    } catch (err) {
      console.error("[UserTopUpWallet] error:", err);
      setUserWalletState('error');
    }
  }, [userData, lang, walletData, userWalletState]);

  /**
   * Run the load ONCE per distinct input — never automatically after a failure.
   *
   * This effect used to depend on `handleUserTopUpWallet`, whose useCallback deps include
   * `userWalletState`. So every state change produced a new callback identity, which re-fired the
   * effect. The in-callback guard blocks re-entry while 'loading' but NOT after 'error', so a
   * failure looped: error -> new callback -> effect -> loading -> fetch fails -> error -> ...
   * That is the loading/error flicker; it was an infinite auto-retry, not a rendering problem.
   *
   * The key includes `retryToken`, so an explicit user retry re-runs it while a failure alone
   * does not.
   */
  const attemptedKeyRef = useRef<string | null>(null);
  useEffect(() => {
    const key = `${userData?.usersId ?? ''}|${paymentWalletId ?? ''}|${retryToken ?? 0}`;
    if (attemptedKeyRef.current === key) return;
    attemptedKeyRef.current = key;
    handleUserTopUpWallet();
    // handleUserTopUpWallet is deliberately NOT a dependency: its identity changes on every state
    // change, which is exactly what caused the loop above.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [userData?.usersId, paymentWalletId, retryToken]);


  const fetchPaymentWalletModel = useCallback(async (
    userData: UserData,
    limitBy: number,
    paginateModel: PaginateModel
  ): Promise<PaymentWalletModel[]> => {
    if (!userData) return [];

    try {

      const { data, error } = await supabaseBrowser.rpc(profileType === 'ProfileType.buy' ? "fetch_top_up_wallets" : "fetch_withdraw_wallets", {
        p_locale: lang,
        p_limit_by: limitBy,
        p_after_wallets: paginateModel.toJson(),
      });

      if (error) {
        console.error("[PaymentWalletModel] error:", error);
        return [];
      }
      return (data || []).map((row: BackendBuyPaymentWalletModel | BackendSellPaymentWalletModel) => new PaymentWalletModel(profileType === 'ProfileType.buy' ? 'PaymentType.buy' : 'PaymentType.sell',row));
    } catch (err) {
      console.error("[PaymentWalletModel] error:", err);
      return [];
    }
  }, [lang]);

  const extractLatest = useCallback((userPaymentWalletModel: PaymentWalletModel[]) => {
    if (userPaymentWalletModel.length > 0) {
      const lastItem = userPaymentWalletModel[userPaymentWalletModel.length - 1];
      setPaginateModel(new PaginateModel({ sortId: lastItem.sortCreatedId }));
    }
  }, []);

  const processPaymentWalletModelPaginate = useCallback((userPaymentWalletModel: PaymentWalletModel[]) => {
    const oldPaymentWalletModelIds = walletsModel.map((e) => e.paymentWalletId);
    const newPaymentWalletModel = [...walletsModel];

    for (const wallet of userPaymentWalletModel) {
      if (!oldPaymentWalletModelIds.includes(wallet.paymentWalletId)) {
        newPaymentWalletModel.push(wallet);
      }
    }

    setPaymentWalletModel(newPaymentWalletModel);
  }, [walletsModel, setPaymentWalletModel]);

  const callPaginate = useCallback(async (): Promise<boolean> => {
    if (!userData || walletsModel.length <= 0) return false;

    const wallets = await fetchPaymentWalletModel(userData, 20, paginateModel);
    if (wallets.length > 0) {
      extractLatest(wallets);
      processPaymentWalletModelPaginate(wallets);
      return true;
    }
    return false;
  }, [userData, walletsModel, paginateModel, fetchPaymentWalletModel, extractLatest, processPaymentWalletModelPaginate]);

  const refreshData = useCallback(async () => {
    if (!userData || walletsModel.length > 0) return;

    const wallets = await fetchPaymentWalletModel(userData, 100, paginateModel);
    if (wallets.length > 0) {
      extractLatest(wallets);
      setPaymentWalletModel(wallets);
    }
  }, [userData, walletsModel, paginateModel, fetchPaymentWalletModel, extractLatest, setPaymentWalletModel]);

  // Handle wallet amount change
  const handleWalletAmountChange = useCallback((e: React.ChangeEvent<HTMLInputElement>) => {
    const value = e.target.value;
    if (/^\d*\.?\d*$/.test(value) || value === '') {
      setWalletAmount(value);
      if (paymentSwitch === 'wallet' && walletData?.paymentWalletRate) {
        const numValue = parseFloat(value) || 0;
        setPaymentAmount(numValue);
        setAcademixAmount(parseFloat((numValue * walletData.paymentWalletRate).toFixed(2)).toString());
      }
    }
  }, [paymentSwitch, walletData?.paymentWalletRate]);

  // Handle academix amount change
  const handleAcademixAmountChange = useCallback((e: React.ChangeEvent<HTMLInputElement>) => {
    const value = e.target.value;
    if (/^\d*\.?\d*$/.test(value) || value === '') {
      setAcademixAmount(value);
      if (paymentSwitch === 'academix' && walletData?.paymentWalletRate) {
        const numValue = parseFloat(value) || 0;
        setPaymentAmount(numValue);
        if(numValue > 0)setWalletAmount((numValue / walletData.paymentWalletRate).toString());
        if(numValue <= 0)setWalletAmount('');
      }
    }
  }, [paymentSwitch, walletData?.paymentWalletRate]);

  // Switch between wallet and academix
  const switchPaymentMode = useCallback(() => {
    setPaymentSwitch(prev => prev === 'wallet' ? 'academix' : 'wallet');
  }, []);

  // Calculate fee
  const calculateFee = useCallback((type: string, value: number) => {
    if (!walletData) return 0;
    
    let feeValue = 0;
    
    if (type === 'PaymentType.buy') {
      // BUY MODE: User pays wallet currency, receives ADC
      // Fee is calculated on wallet currency amount and displayed in wallet currency
      if (walletData.paymentWalletRateType === 'RateType.PERCENT') {
        feeValue = (walletData.paymentWalletFee / 100) * value;
      } else if (walletData.paymentWalletRateType === 'RateType.FEE') {
        feeValue = walletData.paymentWalletFee;
      } else if (walletData.paymentWalletRateType === 'RateType.FUNCTION') {
        feeValue = Math.max(walletData.paymentWalletFeeFlat, (value * walletData.paymentWalletFee) / 100);
      }
    } else {
      // SELL MODE: User receives wallet currency, pays ADC
      // Fee is calculated on ADC amount and displayed in ADC
      const adcAmount = value * (walletData.paymentWalletRate || 0);
      if (walletData.paymentWalletRateType === 'RateType.PERCENT') {
        feeValue = (walletData.paymentWalletFee / 100) * adcAmount;
      } else if (walletData.paymentWalletRateType === 'RateType.FEE') {
        // Fixed fee in wallet currency, convert to ADC
        feeValue = walletData.paymentWalletFee * (walletData.paymentWalletRate || 0);
      } else if (walletData.paymentWalletRateType === 'RateType.FUNCTION') {
        const flatFeeInADC = walletData.paymentWalletFeeFlat * (walletData.paymentWalletRate || 0);
        const percentFee = (adcAmount * walletData.paymentWalletFee) / 100;
        feeValue = Math.max(flatFeeInADC, percentFee);
      }
    }

    return parseFloat(feeValue.toFixed(2));
  }, [walletData]);

  // Format number with commas
  const formatNumber = useCallback((num: number) => {
    return parseFloat(num.toFixed(2)).toString();
  }, []);

  useEffect(() => {
    setIsFocused(paymentSwitch === 'academix');
  }, [paymentSwitch]);

  const loadWallets = useCallback(() => {
    if(!userData)  return;
    demandPaymentWalletModel(async ({ get, set }) => {
      walletSelectController.setSelectionState("loading");
      const wallets = await fetchPaymentWalletModel(userData!, 100, new PaginateModel());

      if (!wallets) {
        walletSelectController.setSelectionState("error");
        return;
      }

      extractLatest(wallets);
      if (wallets.length > 0) {
        set(wallets);
        walletSelectController.setSelectionState("data");
      } else {
        walletSelectController.setSelectionState("empty");
      }
    });
  }, [demandPaymentWalletModel, fetchPaymentWalletModel, userData, extractLatest, walletSelectController]);

  const openWallet = useCallback(() => {
    if (!userData || !modify) return;
    walletSelectController.toggle();
    loadWallets();
  }, [isFocused, userData, walletSelectController, loadWallets]);

  const handleWalletSearch = useCallback((query: string) => {
    setWalletQuery(query);
  }, []);

  // Reset amounts when wallet changes
  useEffect(() => {
    if (walletData) {
      setWalletAmount('');
      setAcademixAmount('');
      setPaymentAmount(0);
    }
  }, [walletData?.paymentWalletId]);

  const filteredWallets = useMemo(() => {
    if (!searchWalletQuery) return walletsModel;

    const filters = walletsModel.filter(item =>
      item.paymentWalletIdentity.toLowerCase().includes(searchWalletQuery.toLowerCase()) ||
      item.paymentWalletCurrency.toLowerCase().includes(searchWalletQuery.toLowerCase())
    );

    if (filters.length <= 0 && walletsModel.length > 0) {
      walletSelectController.setSelectionState("empty");
    }

    return filters;
  }, [walletsModel, searchWalletQuery]);

  const handleWalletSelect = useCallback((wallet: PaymentWalletModel) => {
    setWalletData(wallet);
    walletSelectController.close();
  }, [walletSelectController]);

  const getInitials = useCallback((text: string): string => {
    const words = text.trim().split(' ');
    if (words.length === 1) return words[0][0].toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }, []);

  // Render nothing until there is data — exactly as payment-method / payment-network /
  // payment-profile already do. Loading and error are surfaced ONCE, by the page, from the
  // aggregate above; retry lives there too, so nothing is lost by not drawing them here.
  if (!walletData) return null;

  return (
    <div className={styles.experienceContainer}>
      <h2 className={`${applyTheme(styles, 'experienceTitle')}`}>
        {t('payment_wallet_text')}
      </h2>

      {
       entryMode
      ?<div className={`${applyTheme(styles, 'paymentWalletContainer')}`}>
        <div className={styles.walletHeader}>
          <div className={styles.walletImageContainer} onClick={switchPaymentMode}>
            {isFocused ? (
              <div className={styles.swapIcon}>
                <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
                  <path d="M6.99 11L3 15l3.99 4v-3H14v-2H6.99v-3zM21 9l-3.99-4v3H10v2h7.01v3L21 9z"/>
                </svg>
              </div>
            ) : (
              <div className={styles.walletImage}>
                {walletData.paymentWalletImage ? (
                  <img src={walletData.paymentWalletImage} alt={walletData.paymentWalletIdentity} />
                ) : (
                  <div className={styles.walletInitials}>{getInitials(walletData.paymentWalletIdentity)}</div>
                )}
              </div>
            )}
          </div>

          <div role='button' onClick={openWallet} className={styles.walletInfo}>
            <div className={styles.walletCurrency}>
              {paymentSwitch === 'academix' && isFocused ? academixPaymentWallet.paymentWalletCurrency : walletData.paymentWalletCurrency}
                <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
                  <path d="M7 10l5 5 5-5z"/>
                </svg>
            </div>
            <div className={styles.walletName}>
              {paymentSwitch === 'academix' && isFocused ? academixPaymentWallet.paymentWalletIdentity : walletData.paymentWalletIdentity}
            </div>
          </div>

          <div className={styles.rateInfo}>
            <div className={styles.rateLabel}>{t('rate_text')}</div>
            <div className={styles.rateValue}>{walletData.paymentWalletRate}</div>
          </div>
        </div>

        <div className={styles.amountInputContainer}>
          <TextInput
            ref={paymentSwitch === 'wallet' ? walletInputRef : academixInputRef}
            value={paymentSwitch === 'wallet' ? walletAmount : academixAmount}
            onChange={(_, e) => (paymentSwitch === 'wallet' ? handleWalletAmountChange(e) : handleAcademixAmountChange(e))}
            hint="0.00"
            keyboardType="decimal"
            pattern="^\d+(\.\d*)?$"
            classNames={{
              root: styles.textInputRoot,
              input: styles.amountInput,
            }}
          />
        </div>

        <div className={styles.infoContainer}>
          <div className={styles.feeInfo}>
            <div className={styles.feeLabel}>
              {paymentSwitch === 'wallet' ? (
                `${t('min_text')}: ${walletData.paymentWalletCurrency}${walletData.paymentWalletMin} `
              ) : (
                <div className={styles.feeContainer}>
                  {t('fee_text')}:{' '}
                  {walletData.paymentWalletType === 'PaymentType.buy' ? (
                    walletData.paymentWalletCurrency
                  ) : (
                    <CurrencySymbol className={styles.academixIconLarge} />
                  )}
                  {calculateFee(
                    walletData.paymentWalletType, (Number(walletAmount) || 0)
                  )}
                </div>
              )}
            </div>
          </div>
          <div className={styles.feeValue}>
            {paymentSwitch === 'academix' ? (
              `${t('min_text')}: ${walletData.paymentWalletCurrency}${walletData.paymentWalletMin} `
            ) : (
              <div className={styles.valueContainer}>
                {t('fee_text')}:{' '}
                {walletData.paymentWalletType === 'PaymentType.buy' ? (
                  walletData.paymentWalletCurrency
                ) : (
                  <CurrencySymbol className={styles.academixIconLarge} />
                )}
                {calculateFee(
                  walletData.paymentWalletType, (Number(walletAmount) || 0)
                )}
              </div>
            )}
          </div>
        </div>

        <div className={styles.convertedAmount}>
          <div className={styles.currencySymbol}>
            {paymentSwitch === 'academix' && isFocused ? (
              walletData.paymentWalletCurrency
            ) : (
              <CurrencySymbol className={styles.academixIconLarge} />
            )}
          </div>
          <div className={styles.convertedValue}>
            {formatNumber(
              paymentSwitch === 'wallet' ?
              (parseFloat(academixAmount) || 0) :
              (parseFloat(walletAmount) || 0)
            )}
          </div>
        </div>
      </div>
       : <button onClick={openWallet} className={`${applyTheme(styles, 'selectButton')}`}>
          {walletData ? (
            <div className={styles.selectedMethod}>
              <div className={styles.methodImage}>
                {walletData.paymentWalletImage ? (
                  <img src={walletData.paymentWalletImage} alt={walletData.paymentWalletIdentity} />
                ) : (
                  <div className={styles.methodInitials}>{getInitials(walletData.paymentWalletIdentity)}</div>
                )}
              </div>
              <div className={`${applyTheme(styles, 'methodInfo')}`}>
                <div className={styles.methodName}>{walletData.paymentWalletIdentity}</div>
                <div className={styles.methodCountry}>{walletData.paymentWalletCurrency}</div>
              </div>
            </div>
          ) : (
            <div className={styles.placeholder}>
              {t('select_payment_wallet')}
            </div>
          )}
          <svg className={styles.chevron} xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
            <path d="M7 10l5 5 5-5z"/>
          </svg>
        </button>
      }

      <SelectionViewer
        historyRoute="payment-wallet"
        id={walletSelectId}
        isOpen={walletSelectIsOpen}
        onClose={walletSelectController.close}
        onPaginate={callPaginate}
        titleProp={{
          text: t('select_wallet'),
          textColor: theme === 'light' ?  "#000" : "#fff"
        }}
        cancelButton={{
          position: "right",
          onClick: walletSelectController.close,
          view: <DialogCancel />
        }}
        searchProp={{
          text: t('search'),
          onChange: handleWalletSearch,
          background: theme === 'light' ?  "#f5f5f5" : "#272727",
          textColor: theme === 'light' ?  "#000" : "#fff",
          padding: { l: "4px", r: "4px", t: "0px", b: "0px" },
          autoFocus: false,
        }}
        loadingProp={{
          view: <LoadingView text={t('loading')}/>,
        }}
        noResultProp={{
          view: <NoResultsView text="No results found." buttonText="Try Again" onButtonClick={loadWallets} />,
        }}
        errorProp={{
          view: <ErrorView text="Error occurred." buttonText="Try Again" onButtonClick={loadWallets} />,
        }}
        layoutProp={{
          gapBetweenHandleAndTitle: "16px",
          gapBetweenTitleAndSearch: "8px",
          gapBetweenSearchAndContent: "16px",
          backgroundColor:  theme === 'light' ?  "#fff" : "#121212",
          handleColor: "#888",
          handleWidth: "48px"
        }}
        childrenDirection="vertical"
        snapPoints={[0, 1]}
        initialSnap={1}
        minHeight="65dvh"
        maxHeight="90dvh"
        closeThreshold={0.2}
        selectionState={walletSelectionState}
        zIndex={1000}
      >
        {filteredWallets.map((item) => (
          <WalletItem
            key={item.paymentWalletId}
            onClick={() => handleWalletSelect(item)}
            wallet={item}
            isSelected={item.paymentWalletId === walletData.paymentWalletId}
          />
        ))}
      </SelectionViewer>
    </div>
  );
}