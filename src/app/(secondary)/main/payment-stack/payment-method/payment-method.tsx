'use client';

// How you pay (or how you are paid), redesigned 23 Dec 2026 (old version: _unused/academix-web/payment-v1/).
//  - Loads on its own when it appears, not only when the sheet opens, so the row can show what is there.
//  - One method: chosen for the person, the row shows it with no chevron.
//  - Its loading and error are drawn in its own row (ChoiceRow), and reported up for the page's state.
//  - The sheet: a picture and one line per method, no search box for a short list (search past eight).

import { useState, useEffect, useCallback, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { BackendPaymentMethodModel, PaymentMethodModel } from '@/models/payment-method-model';
import { PaginateModel } from '@/models/paginate-model';
import { SelectionViewer, useSelectionController } from '@academix-admin/selection-viewer';
import LoadingView from '@/components/LoadingView/LoadingView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import DialogCancel from '@/components/DialogCancel';
import { usePaymentMethodModel } from '@/lib/stacks/payment-method-stack';
import type { ComponentStateProps } from '@/hooks/use-component-state';
import { ChoiceRow, MethodIcon, SheetRow, methodNote } from '../payment-ui/payment-ui';

interface PaymentMethodProps {
  profileType: string;
  walletId: string;
  onMethodSelect: (method: PaymentMethodModel) => void;
  paymentMethodId?: string | null;
  modify?: boolean;
  scopeKey?: string;
}

const SEARCH_FROM = 8;

export default function PaymentMethod({ profileType, walletId, onMethodSelect, paymentMethodId, modify = true, scopeKey = 'payment_flow', onStateChange }: PaymentMethodProps & ComponentStateProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const buy = profileType === 'ProfileType.buy';

  const [methods, demandMethods, , { isHydrated }] = usePaymentMethodModel(lang, scopeKey);
  const [chosen, setChosen] = useState<PaymentMethodModel | null>(null);
  const [loadState, setLoadState] = useState<'loading' | 'error' | 'data'>(methods.length ? 'data' : 'loading');
  const [sheetId, sheet, sheetOpen, sheetState] = useSelectionController();
  const [query, setQuery] = useState('');

  useEffect(() => { onStateChange?.(loadState); }, [loadState, onStateChange]);

  const fetchMethods = useCallback(async (): Promise<PaymentMethodModel[]> => {
    const { data, error } = await supabaseBrowser.rpc(buy ? 'fetch_top_up_methods' : 'fetch_withdraw_methods', {
      p_locale: lang,
      p_limit_by: 100,
      p_wallet_id: walletId,
      p_after_methods: new PaginateModel().toJson(),
    });
    if (error) throw error;
    return (data || []).map((row: BackendPaymentMethodModel) => new PaymentMethodModel(row));
  }, [buy, lang, walletId]);

  const load = useCallback(() => {
    if (!userData) return;
    demandMethods(async ({ set }) => {
      if (!methods.length) setLoadState('loading');
      sheet.setSelectionState('loading');
      try {
        const list = await fetchMethods();
        set(list);
        setLoadState('data');
        sheet.setSelectionState(list.length ? 'data' : 'empty');
      } catch (err) {
        console.error('[PaymentMethod] load failed:', err);
        if (!methods.length) setLoadState('error');
        sheet.setSelectionState('error');
      }
    });
  }, [userData, demandMethods, fetchMethods, methods.length, sheet]);

  useEffect(() => { if (isHydrated) load(); }, [isHydrated, walletId]); // eslint-disable-line react-hooks/exhaustive-deps

  // Choose: the one asked for, or the only one there is.
  useEffect(() => {
    if (!methods.length) { setChosen(null); return; }
    const wanted = paymentMethodId ? methods.find((m) => m.paymentMethodId === paymentMethodId) : null;
    if (wanted) { setChosen(wanted); return; }
    if (chosen && methods.some((m) => m.paymentMethodId === chosen.paymentMethodId)) return;
    setChosen(methods.length === 1 ? methods[0] : null);
  }, [methods, paymentMethodId]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => { if (chosen) onMethodSelect(chosen); }, [chosen]); // eslint-disable-line react-hooks/exhaustive-deps

  const single = methods.length === 1;
  const canChange = modify && !single;

  const shown = useMemo(() => {
    const q = query.trim().toLowerCase();
    return q ? methods.filter((m) => m.paymentMethodIdentity.toLowerCase().includes(q)) : methods;
  }, [methods, query]);

  const open = () => {
    if (!canChange) return;
    sheet.setSelectionState(methods.length ? 'data' : 'loading');
    sheet.open();
    if (!methods.length) load();
  };

  return (
    <>
      <ChoiceRow
        title={buy ? t('payx_how_you_pay') : t('payx_how_you_get_paid')}
        icon={<MethodIcon checker={chosen?.paymentMethodChecker} />}
        value={chosen?.paymentMethodIdentity}
        note={chosen ? methodNote(chosen.paymentMethodChecker, t) : null}
        placeholder={t('select_payment_method')}
        onClick={open}
        disabled={!canChange}
        state={loadState === 'data' && !methods.length ? 'error' : loadState}
        onRetry={load}
      />

      <SelectionViewer
        historyRoute="payment-method"
        id={sheetId}
        isOpen={sheetOpen}
        onClose={sheet.close}
        titleProp={{ text: buy ? t('payx_how_you_pay') : t('payx_how_you_get_paid'), textColor: theme === 'light' ? '#000' : '#fff' }}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }}
        {...(methods.length > SEARCH_FROM ? {
          searchProp: {
            text: t('search'),
            onChange: setQuery,
            background: 'var(--sunken)',
            textColor: theme === 'light' ? '#000' : '#fff',
            padding: { l: '4px', r: '4px', t: '0px', b: '0px' },
            autoFocus: false,
          },
        } : {})}
        loadingProp={{ view: <LoadingView text={t('loading')} /> }}
        noResultProp={{ view: <NoResultsView text={t('payx_no_methods')} buttonText={t('try_again')} onButtonClick={load} /> }}
        errorProp={{ view: <ErrorView text={t('payx_load_failed')} buttonText={t('try_again')} onButtonClick={load} /> }}
        layoutProp={{
          gapBetweenHandleAndTitle: '16px',
          gapBetweenTitleAndSearch: '8px',
          gapBetweenSearchAndContent: '12px',
          backgroundColor: 'var(--bg)',
          handleColor: '#888',
          handleWidth: '48px',
          maxWidth: '640px',
        }}
        childrenDirection="vertical"
        snapPoints={[0, 1]}
        initialSnap={1}
        closeThreshold={0.2}
        selectionState={sheetState}
        zIndex={1000}
      >
        {shown.map((m) => (
          <SheetRow
            key={m.paymentMethodId}
            icon={<MethodIcon checker={m.paymentMethodChecker} />}
            title={m.paymentMethodIdentity}
            note={methodNote(m.paymentMethodChecker, t)}
            selected={chosen?.paymentMethodId === m.paymentMethodId}
            onClick={() => { setChosen(m); sheet.close(); }}
          />
        ))}
      </SelectionViewer>
    </>
  );
}
