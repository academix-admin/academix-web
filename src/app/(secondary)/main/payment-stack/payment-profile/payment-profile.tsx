'use client';

// The account money comes from or goes to, redesigned 23 Dec 2026 (old version: _unused/academix-web/payment-v1/).
//  - Loads on its own when it appears; one account is chosen for the person, and an account just added (it
//    comes back first in the list) is chosen when they return from Add account.
//  - No account yet: the row itself is "Add a bank account", not an empty sheet.
//  - Account numbers show their last four digits; each bank has its badge.
//  - Its loading and error stay in its own row; the sheet offers "add" before the list.
//  Methods that need no details (one-time account, OPay) never show this row: the page gets or creates the
//  account itself (NO_DETAILS_METHODS).

import { useState, useEffect, useCallback, useRef, type ReactNode } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { BackendPaymentProfileModel, PaymentProfileModel } from '@/models/payment-profile-model';
import { PaginateModel } from '@/models/paginate-model';
import { SelectionViewer, useSelectionController } from '@academix-admin/selection-viewer';
import LoadingView from '@/components/LoadingView/LoadingView';
import ErrorView from '@/components/ErrorView/ErrorView';
import DialogCancel from '@/components/DialogCancel';
import { usePaymentProfileModel } from '@/lib/stacks/payment-profile-stack';
import type { ComponentStateProps } from '@/hooks/use-component-state';
import { AddChoice, AddRow, BankBadge, ChoiceRow, MethodIcon, SheetRow, maskAccount } from '../payment-ui/payment-ui';

interface PaymentProfileProps {
  profileType: string;
  methodId: string;
  methodType: string;
  onProfileSelect: (profile: PaymentProfileModel | null) => void;
  onCreateProfile: () => void;
  /** False when the method allows one account and it exists. */
  canAdd?: boolean;
  scopeKey?: string;
}

/** How an account reads: its title, a second line, and its picture. */
export function describeProfile(p: PaymentProfileModel, methodType: string, t: (k: string) => string): { title: string; note: string | null; icon: ReactNode } {
  const d = p.paymentDetails;
  switch (methodType) {
    case 'PaymentMethod.bank_transfer':
      return { title: [d?.bankName, maskAccount(d?.accountNumber)].filter(Boolean).join('  '), note: d?.fullname || null, icon: <BankBadge name={d?.bankName} /> };
    case 'PaymentMethod.ussd':
      return { title: d?.bankName || t('error_text'), note: t('payx_note_ussd_bank'), icon: <BankBadge name={d?.bankName} /> };
    case 'PaymentMethod.mobile_money':
      return { title: d?.phone || t('error_text'), note: d?.network || null, icon: <MethodIcon checker={methodType} /> };
    default:
      return { title: t('payx_your_account'), note: null, icon: <MethodIcon checker={methodType} /> };
  }
}

export default function PaymentProfile({ profileType, methodId, methodType, onProfileSelect, onCreateProfile, canAdd = true, scopeKey = 'payment_flow', onStateChange }: PaymentProfileProps & ComponentStateProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const buy = profileType === 'ProfileType.buy';

  const [profiles, demandProfiles, , { isHydrated }] = usePaymentProfileModel(lang, scopeKey);
  const [chosen, setChosen] = useState<PaymentProfileModel | null>(null);
  const [loadState, setLoadState] = useState<'loading' | 'error' | 'data'>(profiles.length ? 'data' : 'loading');
  const [sheetId, sheet, sheetOpen, sheetState] = useSelectionController();
  const seen = useRef<Set<string> | null>(null);

  useEffect(() => { onStateChange?.(loadState); }, [loadState, onStateChange]);

  const fetchProfiles = useCallback(async (): Promise<PaymentProfileModel[]> => {
    const { data, error } = await supabaseBrowser.rpc(buy ? 'fetch_top_up_profiles' : 'fetch_withdraw_profiles', {
      p_locale: lang,
      p_limit_by: 100,
      p_method_id: methodId,
      p_after_profiles: new PaginateModel().toJson(),
    });
    if (error) throw error;
    // Newest first: an account just added is at the top.
    return (data || []).map((row: BackendPaymentProfileModel) => new PaymentProfileModel(row)).reverse();
  }, [buy, lang, methodId]);

  const load = useCallback(() => {
    if (!userData) return;
    demandProfiles(async ({ set }) => {
      if (!profiles.length) setLoadState('loading');
      sheet.setSelectionState('loading');
      try {
        const list = await fetchProfiles();
        set(list);
        setLoadState('data');
        sheet.setSelectionState(list.length ? 'data' : 'empty');
      } catch (err) {
        console.error('[PaymentProfile] load failed:', err);
        if (!profiles.length) setLoadState('error');
        sheet.setSelectionState('error');
      }
    });
  }, [userData, demandProfiles, fetchProfiles, profiles.length, sheet]);

  useEffect(() => { if (isHydrated) load(); }, [isHydrated, methodId]); // eslint-disable-line react-hooks/exhaustive-deps

  // Choose: an account that was not there before (just added), else the only one, else keep the choice.
  useEffect(() => {
    const ids = new Set(profiles.map((p) => p.paymentProfileId));
    const before = seen.current;
    seen.current = ids;
    if (!profiles.length) { setChosen(null); return; }
    const added = before && before.size > 0 ? profiles.find((p) => !before.has(p.paymentProfileId)) : null;
    if (added) { setChosen(added); return; }
    if (chosen && ids.has(chosen.paymentProfileId)) return;
    setChosen(profiles[0]);   // newest saved account
  }, [profiles]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => { onProfileSelect(chosen); }, [chosen]); // eslint-disable-line react-hooks/exhaustive-deps

  const title = buy
    ? (methodType === 'PaymentMethod.mobile_money' ? t('payx_your_number') : t('payx_your_bank'))
    : t('payx_send_to');
  const addText = methodType === 'PaymentMethod.mobile_money' ? t('payx_add_number') : t('payx_add_bank_account');
  const shown = chosen ? describeProfile(chosen, methodType, t) : null;

  const add = () => { sheet.close(); onCreateProfile(); };

  if (loadState === 'data' && profiles.length === 0) {
    return <AddChoice title={title} text={addText} note={t('payx_add_note')} onClick={onCreateProfile} />;
  }

  return (
    <>
      <ChoiceRow
        title={title}
        icon={shown?.icon}
        value={shown?.title}
        note={shown?.note}
        placeholder={t('select_payment_profile')}
        onClick={() => { sheet.setSelectionState('data'); sheet.open(); }}
        state={loadState}
        onRetry={load}
      />

      <SelectionViewer
        historyRoute="payment-profile"
        id={sheetId}
        isOpen={sheetOpen}
        onClose={sheet.close}
        titleProp={{ text: title, textColor: theme === 'light' ? '#000' : '#fff' }}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }}
        loadingProp={{ view: <LoadingView text={t('loading')} /> }}
        noResultProp={{ view: <AddRow text={addText} onClick={add} /> }}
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
        {canAdd && <AddRow key="add" text={addText} onClick={add} />}
        {profiles.map((p) => {
          const d = describeProfile(p, methodType, t);
          return (
            <SheetRow
              key={p.paymentProfileId}
              icon={d.icon}
              title={d.title}
              note={d.note}
              selected={chosen?.paymentProfileId === p.paymentProfileId}
              onClick={() => { setChosen(p); sheet.close(); }}
            />
          );
        })}
      </SelectionViewer>
    </>
  );
}
