'use client';

// Add a payment account (ACADEMIX_PLAN 5.4b, redesigned 23 Dec 2026; old page: _unused/academix-web/payment-v1/).
//  - From top up or withdraw it knows the wallet, the method and the direction: it asks only for the details
//    (the bank, the account number). Opened on its own (Payment page), it asks what the account is for first.
//  - The Top up / Withdraw switches are gone: an account is saved for the flow it was added from.
//  - The account name is looked up by itself once the number is complete; no Search button, the result is a
//    card with the name, and a wrong number says so in the field.
//  - Banks show a badge, never their code.
//  - Saved: back to the flow, which chooses the new account (it comes first in the list). Saving an account that
//    already exists is not an error (_pay_03).

import { useState, useCallback, useEffect, useMemo, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { TextInput } from '@academix-admin/forms';
import { useNav, Scaffold } from '@academix-admin/navigation-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { SelectionViewer, useSelectionController } from '@academix-admin/selection-viewer';
import { useDialog } from '@academix-admin/dialog-viewer';
import { Header } from '@academix-admin/header';
import { ensureSession } from '@/utils/checkers';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from '@/lib/stacks/user-stack';
import { usePaymentProfileModel } from '@/lib/stacks/payment-profile-stack';
import PaymentWallet from '../../payment-stack/payment-wallet/payment-wallet';
import PaymentMethod from '../../payment-stack/payment-method/payment-method';
import PaymentNetwork from '../../payment-stack/payment-network/payment-network';
import { PaymentWalletModel } from '@/models/payment-wallet-model';
import { PaymentMethodModel, PaymentNetworkModel } from '@/models/payment-method-model';
import { BackendPaymentProfileModel, PaymentProfileModel } from '@/models/payment-profile-model';
import { PaginateModel } from '@/models/paginate-model';
import { ProfileModel } from '@/models/profile-model';
import LoadingView from '@/components/LoadingView/LoadingView';
import ErrorView from '@/components/ErrorView/ErrorView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import DialogCancel from '@/components/DialogCancel';
import { dialogLayout } from '@/styles/dialog-layout';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import { BankBadge, Check, ChoiceRow, MethodIcon, NO_DETAILS_DATA, NO_DETAILS_METHODS, SheetHeading, SheetRow } from '../../payment-stack/payment-ui/payment-ui';
import styles from './new-profile-page.module.css';

interface BankModel { id: number; code: string; name: string }
interface NewProfileProps { walletId?: string; methodId?: string; profileType?: string; scopeKey: string }
type Direction = 'ProfileType.buy' | 'ProfileType.sell';

const NUBAN = 10;
const POPULAR = [/^opay/i, /^moniepoint/i, /^palmpay/i, /^kuda/i, /^access bank$/i, /^guaranty trust|^gtbank/i, /^zenith/i, /^first bank/i, /^united bank for africa|^uba$/i, /^wema/i];

async function postJson<T>(url: string, body: unknown): Promise<T> {
  const jwt = await ensureSession();
  if (!jwt) throw new Error('no session');
  const res = await fetch(url, { method: 'POST', headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  return res.json();
}

/* ── The bank picker ───────────────────────────────────────────────────── */

function BankField({ methodId, bank, onBank }: { methodId: string; bank: BankModel | null; onBank: (b: BankModel) => void }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const [banks, demandBanks] = useDemandState<BankModel[]>([], { key: 'banksModel', persist: true, scope: 'payment_flow', deps: [lang] });
  const [sheetId, sheet, sheetOpen, sheetState] = useSelectionController();
  const [query, setQuery] = useState('');

  const load = useCallback(() => {
    demandBanks(async ({ set }) => {
      sheet.setSelectionState('loading');
      try {
        const r = await postJson<{ status: string; banks: BankModel[] }>('/api/banks', { methodId });
        if (r.status !== 'BankStatus.success') throw new Error(r.status);
        const list = [...(r.banks || [])].sort((a, b) => a.name.localeCompare(b.name));
        set(list);
        sheet.setSelectionState(list.length ? 'data' : 'empty');
      } catch (err) {
        console.error('[BankField] load failed:', err);
        sheet.setSelectionState('error');
      }
    });
  }, [demandBanks, methodId, sheet]);

  const shown = useMemo(() => {
    const q = query.trim().toLowerCase();
    return q ? banks.filter((b) => b.name.toLowerCase().includes(q)) : banks;
  }, [banks, query]);
  // The banks most people use, first, while nothing is typed (Flutterwave lists 700+ alphabetically).
  const popular = useMemo(() => (query.trim() ? [] : POPULAR.map((re) => banks.find((b) => re.test(b.name))).filter((b): b is BankModel => !!b)), [banks, query]);
  const rest = popular.length ? shown.filter((b) => !popular.includes(b)) : shown;

  const open = () => {
    setQuery('');
    sheet.setSelectionState(banks.length ? 'data' : 'loading');
    sheet.open();
    if (!banks.length) load();
  };

  return (
    <>
      <ChoiceRow
        title={t('bank_label')}
        icon={bank ? <BankBadge name={bank.name} /> : <MethodIcon checker="PaymentMethod.bank_transfer" />}
        value={bank?.name}
        placeholder={t('select_banks')}
        onClick={open}
      />
      <SelectionViewer
        historyRoute="new-profile-bank"
        id={sheetId}
        isOpen={sheetOpen}
        onClose={sheet.close}
        titleProp={{ text: t('select_banks'), textColor: theme === 'light' ? '#000' : '#fff' }}
        cancelButton={{ position: 'right', onClick: sheet.close, view: <DialogCancel /> }}
        searchProp={{
          text: t('payx_search_banks'),
          onChange: setQuery,
          background: 'var(--sunken)',
          textColor: theme === 'light' ? '#000' : '#fff',
          padding: { l: '4px', r: '4px', t: '0px', b: '0px' },
          autoFocus: false,
        }}
        loadingProp={{ view: <LoadingView text={t('loading')} /> }}
        noResultProp={{ view: <NoResultsView text={t('payx_no_bank_match')} buttonText={t('try_again')} onButtonClick={load} /> }}
        errorProp={{ view: <ErrorView text={t('payx_load_failed')} buttonText={t('try_again')} onButtonClick={load} /> }}
        layoutProp={{ gapBetweenHandleAndTitle: '16px', gapBetweenTitleAndSearch: '8px', gapBetweenSearchAndContent: '12px', backgroundColor: 'var(--bg)', handleColor: '#888', handleWidth: '48px', maxWidth: '640px' }}
        childrenDirection="vertical"
        snapPoints={[0, 1]}
        initialSnap={1}
        closeThreshold={0.2}
        selectionState={banks.length && !shown.length ? 'empty' : sheetState}
        zIndex={1000}
      >
        {popular.length > 0 && <SheetHeading key="h-popular" text={t('payx_popular_banks')} />}
        {popular.map((b) => (
          <SheetRow key={`p-${b.id}-${b.code}`} icon={<BankBadge name={b.name} />} title={b.name} selected={bank?.code === b.code}
            onClick={() => { onBank(b); sheet.close(); }} />
        ))}
        {popular.length > 0 && <SheetHeading key="h-all" text={t('payx_all_banks')} />}
        {rest.map((b) => (
          <SheetRow key={`${b.id}-${b.code}`} icon={<BankBadge name={b.name} />} title={b.name} selected={bank?.code === b.code}
            onClick={() => { onBank(b); sheet.close(); }} />
        ))}
      </SelectionViewer>
    </>
  );
}

/* ── Bank account: bank, number, the name found by itself ─────────────── */

type Lookup = { state: 'idle' } | { state: 'checking' } | { state: 'found'; name: string } | { state: 'not_found' } | { state: 'failed' };

function BankAccountFields({ methodId, onChange }: { methodId: string; onChange: (v: { bank: BankModel; number: string; name: string } | null) => void }) {
  const { t } = useLanguage();
  const [bank, setBank] = useState<BankModel | null>(null);
  const [number, setNumber] = useState('');
  const [lookup, setLookup] = useState<Lookup>({ state: 'idle' });
  const ask = useRef(0);

  const check = useCallback(async (b: BankModel, n: string) => {
    const mine = ++ask.current;
    setLookup({ state: 'checking' });
    try {
      const r = await postJson<{ status: string; details?: { account_number: string; account_name: string } }>('/api/account-verification', { accountNumber: n, bankCode: b.code });
      if (mine !== ask.current) return;   // an older answer; the number or bank changed since
      if (r.status === 'AccountStatus.success' && r.details?.account_name) setLookup({ state: 'found', name: r.details.account_name });
      else setLookup({ state: 'not_found' });
    } catch (err) {
      if (mine !== ask.current) return;
      console.error('[BankAccount] lookup failed:', err);
      setLookup({ state: 'failed' });
    }
  }, []);

  useEffect(() => {
    if (bank && number.length === NUBAN) void check(bank, number);
    else { ask.current++; setLookup({ state: 'idle' }); }
  }, [bank, number, check]);

  useEffect(() => {
    onChange(bank && lookup.state === 'found' ? { bank, number, name: lookup.name } : null);
  }, [bank, number, lookup]); // eslint-disable-line react-hooks/exhaustive-deps

  const status = lookup.state === 'found' ? 'valid' : lookup.state === 'not_found' || lookup.state === 'failed' ? 'error' : 'default';
  const helper =
    lookup.state === 'not_found' ? t('payx_account_not_found')
    : lookup.state === 'failed' ? t('payx_lookup_failed')
    : lookup.state === 'checking' ? t('payx_checking_account')
    : number && number.length < NUBAN ? t('payx_digits_left', { n: String(NUBAN - number.length) })
    : undefined;

  return (
    <>
      <BankField methodId={methodId} bank={bank} onBank={(b) => setBank(b)} />
      {bank && (
        <section className={styles.group}>
          <TextInput
            id="accountNumber"
            name="accountNumber"
            label={t('account_number_label')}
            hint={t('payx_account_number_hint')}
            value={number}
            onChange={(v) => setNumber(v.replace(/\D/g, '').slice(0, NUBAN))}
            keyboardType="numeric"
            inputMode="numeric"
            pattern="[0-9]*"
            maxLength={NUBAN}
            autoComplete="off"
            status={status}
            helperText={helper}
            suffix={lookup.state === 'checking' ? <span className={styles.spinner} aria-hidden="true" /> : lookup.state === 'found' ? <Check /> : undefined}
            classNames={authFieldClasses(status)}
          />
          {lookup.state === 'failed' && (
            <button type="button" className={styles.textButton} onClick={() => bank && check(bank, number)}>{t('try_again')}</button>
          )}
          {lookup.state === 'found' && (
            <div className={styles.found} role="status">
              <BankBadge name={bank.name} />
              <span className={styles.foundText}>
                <span className={styles.foundLabel}>{t('payx_account_holder')}</span>
                <span className={styles.foundName}>{lookup.name}</span>
                <span className={styles.foundNote}>{bank.name}  •••• {number.slice(-4)}</span>
              </span>
              <Check />
            </div>
          )}
        </section>
      )}
    </>
  );
}

/* ── Mobile money number ───────────────────────────────────────────────── */

function PhoneField({ prefix, length, onPhone }: { prefix: string; length: number; onPhone: (p: string | null) => void }) {
  const { t } = useLanguage();
  const [v, setV] = useState('');
  const done = v.length === length;
  return (
    <TextInput
      id="phoneNumber"
      name="phoneNumber"
      label={t('phone_number_label')}
      hint={t('phone_number_placeholder')}
      value={v}
      onChange={(x) => { const d = x.replace(/\D/g, '').slice(0, length); setV(d); onPhone(d.length === length ? `${prefix}${d}`.replace('+', '') : null); }}
      prefix={`${prefix} `}
      keyboardType="numeric"
      inputMode="numeric"
      maxLength={length}
      status={done ? 'valid' : 'default'}
      helperText={v && !done ? t('payx_digits_left', { n: String(length - v.length) }) : undefined}
      classNames={authFieldClasses(done ? 'valid' : 'default')}
    />
  );
}

/* ── The page ──────────────────────────────────────────────────────────── */

export default function NewProfilePage(props: NewProfileProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_new_profile'));
  const { userData } = useUserData();
  const { walletId, methodId, profileType: fromFlow, scopeKey } = props;
  const inFlow = !!fromFlow && !!methodId;

  const [direction, setDirection] = useState<Direction>((fromFlow as Direction) || 'ProfileType.sell');
  const buy = direction === 'ProfileType.buy';
  const [profiles, , setProfiles] = usePaymentProfileModel(lang, scopeKey);
  const [wallet, setWallet] = useState<PaymentWalletModel | null>(null);
  const [method, setMethod] = useState<PaymentMethodModel | null>(null);
  const [network, setNetwork] = useState<PaymentNetworkModel | null>(null);
  const [details, setDetails] = useState<ProfileModel | null>(null);
  const [saving, setSaving] = useState(false);
  const [nameRefused, setNameRefused] = useState(false);   // _pay_04: the account is in another name
  const errorDialog = useDialog();
  const savedDialog = useDialog();

  const checker = method?.paymentMethodChecker || '';
  const noDetails = NO_DETAILS_METHODS.has(checker);
  const needsNetwork = checker === 'PaymentMethod.mobile_money' && (method?.paymentMethodNetwork?.length ?? 0) > 0;

  const pickDirection = (d: Direction) => {
    if (d === direction) return;
    setDirection(d); setWallet(null); setMethod(null); setNetwork(null); setDetails(null);
  };
  const onWallet = useCallback((w: PaymentWalletModel) => {
    if (wallet?.paymentWalletId === w.paymentWalletId) return;
    setWallet(w); if (!methodId) { setMethod(null); setDetails(null); }
  }, [wallet, methodId]);
  const onMethod = useCallback((m: PaymentMethodModel) => {
    if (method?.paymentMethodId === m.paymentMethodId) return;
    setMethod(m); setNetwork(null); setDetails(null);
  }, [method]);

  // What gets saved, by method.
  useEffect(() => {
    if (!method || !userData) return;
    if (noDetails) setDetails(new ProfileModel().copyWith({ phone: userData.usersPhone, ...{
      'PaymentMethod.private_account': { privateAccount: true },
      'PaymentMethod.opay': { opay: true },
      'PaymentMethod.e_naira': { eNaira: true },
      'PaymentMethod.direct_debit': { directDebit: true },
    }[checker] }));
  }, [method, noDetails, checker, userData]);

  const ready = !!method && !!details && (!needsNetwork || !!network) && !nameRefused;
  useEffect(() => { setNameRefused(false); }, [details]);

  const readBack = async (): Promise<PaymentProfileModel | null> => {
    const { data } = await supabaseBrowser.rpc(buy ? 'fetch_top_up_profiles' : 'fetch_withdraw_profiles', {
      p_locale: lang, p_limit_by: 100, p_method_id: method!.paymentMethodId, p_after_profiles: new PaginateModel().toJson(),
    });
    const rows = ((data || []) as BackendPaymentProfileModel[]).map((r) => new PaymentProfileModel(r));
    return rows[rows.length - 1] ?? null;
  };

  const save = async () => {
    if (!userData || !method || !details || saving) return;
    setSaving(true);
    try {
      const { data, error } = await supabaseBrowser.rpc('submit_or_update_user_profile', {
        p_locale: lang,
        p_method_id: method.paymentMethodId,
        p_profile_type: direction,
        p_profile_data: noDetails ? NO_DETAILS_DATA[checker] : details.toJson(),
        ...(buy ? { p_buy_status: true } : { p_sell_status: true }),
      });
      if (error) throw error;
      if (data?.status === 'PaymentProfile.name_mismatch') { setNameRefused(true); setSaving(false); return; }
      let saved: PaymentProfileModel | null = null;
      if (data?.status === 'PaymentProfile.success' && data.payment_profile_details) saved = new PaymentProfileModel(data.payment_profile_details);
      else if (data?.status === 'PaymentProfile.exists') saved = await readBack();
      if (!saved) throw new Error(data?.status || 'not saved');

      // Newest first, the same order the flow reads: it chooses this account when the person returns.
      setProfiles([saved, ...profiles.filter((p) => p.paymentProfileId !== saved!.paymentProfileId)]);
      setSaving(false);
      if (inFlow) await nav.pop();
      else savedDialog.open(<p className={styles.dialogText}>{t('payx_account_saved')}</p>);
    } catch (err) {
      console.error('[NewProfile] save failed:', err);
      setSaving(false);
      errorDialog.open(<p className={styles.dialogText}>{t('payx_save_failed')}</p>);
    }
  };

  const heading = inFlow
    ? (checker === 'PaymentMethod.ussd' ? t('payx_add_your_bank') : checker === 'PaymentMethod.mobile_money' ? t('payx_add_number') : t('payx_add_bank_account'))
    : t('new_profile_text');
  const lead = inFlow
    ? (buy ? (checker === 'PaymentMethod.ussd' ? t('payx_add_ussd_lead') : t('payx_add_topup_lead')) : t('payx_add_withdraw_lead'))
    : t('payment_account_intro');

  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<Header title={heading} theme={theme} onBack={() => nav.pop()} position="static" />}
    >
      <div className={styles.content}>
        <header className={styles.intro}>
          <MethodIcon checker={method?.paymentMethodChecker || 'PaymentMethod.bank_transfer'} size="lg" />
          <p className={styles.lead}>{lead}</p>
        </header>

        {!inFlow && (
          <section className={styles.group}>
            <h2 className={styles.groupTitle}>{t('payx_use_it_to')}</h2>
            <div className={styles.segment} role="radiogroup" aria-label={t('payx_use_it_to')}>
              {(['ProfileType.sell', 'ProfileType.buy'] as Direction[]).map((d) => (
                <button key={d} type="button" role="radio" aria-checked={direction === d}
                  className={`${styles.segmentOption} ${direction === d ? styles.segmentOn : ''}`} onClick={() => pickDirection(d)}>
                  <span className={styles.segmentTitle}>{t(d === 'ProfileType.sell' ? 'payx_receive_withdrawals' : 'payx_pay_top_ups')}</span>
                </button>
              ))}
            </div>
          </section>
        )}

        {/* In a flow the wallet and method are known; they are still mounted (hidden) so the method's details load. */}
        <div className={inFlow ? styles.hidden : styles.stack}>
          <PaymentWallet key={direction} profileType={direction} onWalletData={onWallet} paymentWalletId={walletId} modify={!inFlow} scopeKey={scopeKey} />
          {wallet && (
            <PaymentMethod key={`${direction}-${wallet.paymentWalletId}`} profileType={direction} walletId={wallet.paymentWalletId}
              onMethodSelect={onMethod} paymentMethodId={methodId} modify={!inFlow} scopeKey={scopeKey} />
          )}
        </div>

        {method && needsNetwork && (
          <PaymentNetwork key={`network-${method.paymentMethodId}`} paymentMethodId={method.paymentMethodId} onNetworkSelect={setNetwork} scopeKey={scopeKey} />
        )}

        {method && userData && checker === 'PaymentMethod.bank_transfer' && (
          <BankAccountFields key={method.paymentMethodId} methodId={method.paymentMethodId}
            onChange={(v) => setDetails(v ? new ProfileModel().copyWith({ phone: userData.usersPhone, bankCode: v.bank.code, bankName: v.bank.name, accountNumber: v.number, fullname: v.name }) : null)} />
        )}
        {method && userData && checker === 'PaymentMethod.ussd' && (
          <UssdBank methodId={method.paymentMethodId} onBank={(b) => setDetails(new ProfileModel().copyWith({ phone: userData.usersPhone, bankCode: b.code, bankName: b.name }))} />
        )}
        {method && userData && checker === 'PaymentMethod.mobile_money' && (!needsNetwork || network) && (
          <section className={styles.group}>
            <PhoneField prefix={method.countryPhoneCode} length={method.countryPhoneDigits}
              onPhone={(p) => setDetails(p ? new ProfileModel().copyWith({ phone: p, network: network?.identity }) : null)} />
          </section>
        )}
        {method && noDetails && <p className={styles.note}>{t('payx_nothing_to_fill')}</p>}
        {nameRefused && <p className={styles.refused} role="alert">{t('payx_name_mismatch')}</p>}

        {method && (
          <button type="button" className={styles.primary} onClick={save} disabled={!ready || saving} aria-busy={saving}>
            {saving ? <span className={styles.spinnerOnAccent} aria-hidden="true" /> : t('payx_save_account')}
          </button>
        )}
      </div>

      <errorDialog.DialogViewer
        historyRoute="new-profile-error"
        title={t('error_saving_profile')}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: () => errorDialog.close() }]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
      <savedDialog.DialogViewer
        title={t('success_text')}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: async () => { savedDialog.close(); await nav.pop(); } }]}
        showCancel={false}
        closeOnBackdrop={false}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
    </Scaffold>
  );
}

function UssdBank({ methodId, onBank }: { methodId: string; onBank: (b: BankModel) => void }) {
  const [bank, setBank] = useState<BankModel | null>(null);
  return <BankField methodId={methodId} bank={bank} onBank={(b) => { setBank(b); onBank(b); }} />;
}
