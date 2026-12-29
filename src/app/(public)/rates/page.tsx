'use client';

import { useEffect, useState } from 'react';
import { TextInput } from '@academix-admin/forms';
import ErrorView from '@/components/ErrorView/ErrorView';
import Guide, { useGuide, type GuideParams } from '@/components/Guide/Guide';
import tool from '@/components/Guide/tool.module.css';
import { CheckIcon, ChevronDownIcon } from '@/components/Icons/Icons';
import PageLoading from '@/components/Skeleton/PageLoading';
import { useLanguage } from '@/context/LanguageContext';
import { useOpen } from '@/lib/stacks/open-stack';
import { publicList } from '@/lib/public-lists';
import PayCard from '../../(secondary)/main/payment-stack/pay-flow/pay-card';
import { sumOf, typedAmount, type Terms } from '../../(secondary)/main/payment-stack/pay-flow/pay-money';
import { BankBadge } from '../../(secondary)/main/payment-stack/payment-ui/payment-ui';

type Side = 'buy' | 'sell';
type Wallet = { payment_wallet_id: string; payment_wallet_identity: string; payment_wallet_currency: string; payment_wallet_image: string | null } & Record<`payment_wallet_${Side}_${'rate' | 'min' | 'fee' | 'fee_flat'}`, number> & Record<`payment_wallet_${Side}_rate_type`, string>;
type Way = { payment_method_id: string; payment_method_identity: string; payment_method_image: string | null; payment_method_network: string | null };

/**
 * What a coin is worth (rewritten 28 Dec 2026): in or out, a currency, an amount, and what arrives with the fee said. The card and the sums
 * are Add money's own, so this page never promises what that one does not do.
 */
export default function Rates({ searchParams }: { searchParams: Promise<Partial<GuideParams>> }) {
  const view = useGuide(searchParams), { t } = useLanguage();
  return (
    <Guide view={view} header={t('rates_text')} title={t('rates_title')} line={t('ra_line')} place="guide_rates">
      <Converter />
    </Guide>
  );
}

const Mark = ({ image, name, size }: { image: string | null; name: string; size: number }) =>
  // eslint-disable-next-line @next/next/no-img-element -- a small picture from our own storage
  image ? <img src={image} alt="" width={size} height={size} className={tool.mark} /> : <BankBadge name={name} size="sm" />;

function Converter() {
  const { t, lang } = useLanguage();
  const open = useOpen(), [chosen, setSide] = useState<Side | null>(null), side: Side = chosen ?? (open.add || !open.out ? 'buy' : 'sell');
  const [lists, setLists] = useState<Partial<Record<Side, Wallet[]>>>({}), [failed, setFailed] = useState(false), [tries, setTries] = useState(0);
  const [currency, setCurrency] = useState<string | null>(null), [picking, setPicking] = useState(false), [typed, setTyped] = useState<string | null>(null);
  const [ways, setWays] = useState<{ of: string; list: Way[] } | null>(null);
  const list = lists[side];
  useEffect(() => {
    if (list) return;
    let here = true;
    setFailed(false);
    void publicList<Wallet[]>(side === 'buy' ? 'rates-in' : 'rates-out').then(({ data, error }) => { if (!here) return; if (error || !data?.length) setFailed(true); else setLists((p) => ({ ...p, [side]: [...data].sort((a, b) => Number(b.payment_wallet_currency === 'NGN') - Number(a.payment_wallet_currency === 'NGN')) })); });
    return () => { here = false; };
  }, [side, list, tries]);
  // Naira first: where Academix starts.
  const w = list?.find((x) => x.payment_wallet_id === currency) ?? list?.[0], wallet = w?.payment_wallet_id, of = `${side}:${wallet}:${lang}`;
  useEffect(() => {
    if (!wallet) return;
    let here = true;
    void publicList<Way[]>(side === 'buy' ? 'ways-in' : 'ways-out', { l: lang, wallet }).then(({ data }) => { if (here && data) setWays({ of: `${side}:${wallet}:${lang}`, list: data }); });
    return () => { here = false; };
  }, [wallet, side, lang]);

  const pick = (s: Side) => { setSide(s); setTyped(null); setPicking(false); };
  const head = <div className={tool.switch} role="tablist" aria-label={t('ra_which')}>{(['buy', 'sell'] as const).map((s) => <button key={s} type="button" role="tab" aria-selected={side === s} onClick={() => pick(s)}>{t(s === 'buy' ? 'ra_in' : 'ra_out')}</button>)}</div>;
  if (!w) return <div className={tool.tool}>{head}{failed ? <ErrorView text={t('rates_failed')} buttonText={t('try_again')} onButtonClick={() => setTries(tries + 1)} /> : <PageLoading rows={4} onRetry={() => setTries(tries + 1)} />}</div>;

  const terms: Terms = { rate: w[`payment_wallet_${side}_rate`], min: w[`payment_wallet_${side}_min`], fee: w[`payment_wallet_${side}_fee`], flat: w[`payment_wallet_${side}_fee_flat`] ?? 0, feeType: w[`payment_wallet_${side}_rate_type`] };
  const shown = typed ?? String(Math.max(1000, terms.min)), amount = Number(shown) || 0, cur = w.payment_wallet_currency;
  return (
    <div className={tool.tool}>
      {head}
      <TextInput id="ra-amount" name="ra-amount" aria-label={t(side === 'buy' ? 'am_how' : 'am_out')} hint="0" value={shown} onChange={(v) => setTyped(typedAmount(v))} inputMode="decimal" autoComplete="off"
        classNames={{ root: tool.boxRoot, field: tool.box, input: tool.input, prefix: tool.prefix }}
        prefix={<button type="button" className={tool.unit} aria-expanded={picking} aria-label={t('wallet_change')} onClick={() => setPicking(!picking)}><Mark image={w.payment_wallet_image} name={cur} size={30} />{cur}<ChevronDownIcon /></button>} />
      {picking ? (
        <ul className={tool.list}>{list!.map((x) => <li key={x.payment_wallet_id}><button type="button" aria-pressed={x === w} onClick={() => { setCurrency(x.payment_wallet_id); setTyped(null); setPicking(false); }}>
          <Mark image={x.payment_wallet_image} name={x.payment_wallet_currency} size={32} /><span className={tool.words}><b>{x.payment_wallet_identity}</b><small>{x.payment_wallet_currency}</small></span>{x === w && <CheckIcon />}</button></li>)}</ul>
      ) : <>
        {amount > 0 && amount < terms.min && <p className={tool.said} role="status">{t('ra_least', { n: terms.min.toLocaleString(lang), cur })}</p>}
        <PayCard buy={side === 'buy'} sum={sumOf(terms, amount)} currency={cur} rate={terms.rate} />
        {ways?.of === of && ways.list.length > 0 && <>
          <h2>{t(side === 'buy' ? 'ra_ways_in' : 'ra_ways_out')}</h2>
          <ul className={tool.list}>{ways.list.map((m) => <li key={m.payment_method_id}><div><Mark image={m.payment_method_image} name={m.payment_method_identity} size={32} /><span className={tool.words}><b>{m.payment_method_identity}</b>{m.payment_method_network && <small>{m.payment_method_network}</small>}</span></div></li>)}</ul>
        </>}
        <p>{t('rates_note')}</p>
      </>}
    </div>
  );
}
