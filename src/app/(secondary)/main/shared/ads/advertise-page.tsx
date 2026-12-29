'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Scaffold, useNav, useLocation, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips } from '@academix-admin/forms';
import { useDemandState } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useOpen } from '@/lib/stacks/open-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import FeedScene from '@/components/FeedScene/FeedScene';
import PicturePicker from '@/components/PicturePicker/PicturePicker';
import Room from '@/components/Room/Room';
import Steps, { ChoiceTiles, type Step } from '@/components/Steps/Steps';
import { useAdDashboard, naira, type AdCategory } from './use-ad-dashboard';
import styles from './ads.module.css';
import { advertChanged, moneyMoved } from '@/lib/stacks/effects';
import { useStepBack } from '@/hooks/useStepBack';

/**
 * Advertise (_ads_01, _media_01), one question a screen (owner, 26 Dec 2026): what it is, its picture, its words, who sees it,
 * what you pay for, how much to spend, then one last look. What was typed is kept until it is sent. Short on money? The top up
 * opens inside this stack with the amount needed, and coming back re-reads the wallet.
 * Params: { id } to change an advert (loaded from the dashboard, the database copy): it opens on the last look.
 */

// A tap on a button just below a focused field loses its click on phones (navigation-stack's keyboard handling; USAGE_PATTERN Gaps).
const keepFocus = (e: React.MouseEvent) => e.preventDefault();

const CATEGORIES: { value: AdCategory; scene: string }[] = [
  { value: 'game', scene: 'football' }, { value: 'app', scene: 'tech' }, { value: 'website', scene: 'world' },
  { value: 'socials', scene: 'music' }, { value: 'product', scene: 'food' }, { value: 'event', scene: 'nigeria' },
];
const AGES = [0, 13, 16, 18] as const;
const SPEND = [500, 1000, 2500, 5000];
const LAST = 6;

type Draft = { at: number; category: AdCategory | null; title: string; body: string; link: string; cta: string; image: string; minAge: number; myCountry: boolean; pricing: 'view' | 'tap'; bid: string; fund: string };
const EMPTY: Draft = { at: 0, category: null, title: '', body: '', link: '', cta: '', image: '', minAge: 0, myCountry: false, pricing: 'view', bid: '', fund: '' };
/** People paste "myshop.com": it goes out as a safe link. */
const asLink = (v: string) => { const s = v.trim(); return !s || /^https?:\/\//i.test(s) ? s.replace(/^http:/i, 'https:') : `https://${s}`; };
const linkFine = (v: string) => { if (!v.trim()) return true; try { return new URL(asLink(v)).hostname.includes('.'); } catch { return false; } };

export default function AdvertisePage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const { add: canAdd } = useOpen();
  const nav = useNav();
  const location = useLocation();
  const editId = (location?.params?.id as string | undefined) ?? null;
  const title = t(editId ? 'ads_edit_title' : 'ads_new_title');
  nav.title(title);
  const { data, reload } = useAdDashboard();
  usePageLifecycle(nav, { onResume: reload }, [reload]);   // back from a top up: the wallet is read again

  const usersId = userData?.usersId ?? 'none';
  const [d, , setD] = useDemandState<Draft>(EMPTY, { key: `ad-draft:${usersId}:${editId ?? 'new'}`, scope: 'secondary_flow', deps: [usersId, editId] });
  const put = useCallback((patch: Partial<Draft>) => { setD((prev) => ({ ...prev, ...patch })); setProblem(null); }, [setD]);
  const [busy, setBusy] = useState(false);
  const [picBusy, setPicBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);

  // An edit opens from the dashboard's copy, once, on the last look.
  const filled = useRef(false);
  const editing = useMemo(() => (editId && data ? data.adverts.find((a) => a.campaign_id === editId) ?? null : null), [editId, data]);
  useEffect(() => {
    if (!editing || filled.current) return;
    filled.current = true;
    setD({ at: LAST, category: editing.category, title: editing.title, body: editing.body ?? '', link: editing.link_url ?? '', cta: editing.cta ?? '', image: editing.image_url ?? '',
      minAge: editing.min_age, myCountry: !!editing.countries?.length, pricing: editing.pricing, bid: String(editing.bid), fund: '' });
  }, [editing, setD]);

  const minBid = d.pricing === 'view' ? data?.min_bid_view ?? 10 : data?.min_bid_tap ?? 20;
  const minFund = data?.min_fund ?? 500;
  const bid = Number(d.bid) || 0, fund = Number(d.fund) || 0;
  const wallet = data?.wallet ?? 0, balance = Number(data?.account.balance ?? 0);
  const shortBy = Math.max(0, Math.ceil(fund - wallet));
  const reach = bid > 0 ? Math.floor((balance + fund) / bid) : 0;
  const image = d.image || null;

  const save = async () => {
    if (busy) return;
    setBusy(true); setProblem(null);
    const { data: res, error } = await supabaseBrowser.rpc('advert_my_save', { p: {
      campaign_id: editId, title: d.title.trim(), body: d.body.trim() || null, link_url: asLink(d.link) || null, cta: d.cta.trim() || null,
      image_url: image, category: d.category, pricing: d.pricing, bid, min_age: d.minAge, countries: d.myCountry && userData?.countryId ? [userData.countryId] : null,
      placement: d.pricing === 'tap' ? 'home_banner' : 'rewarded',
    } });
    if (error || res?.status !== 'Ads.saved') {
      setBusy(false);
      setProblem(t(res?.status === 'Ads.bid_too_low' ? 'ads_bid_low' : res?.status === 'Ads.bad_picture' ? 'ads_bad_picture' : 'ads_save_failed', { min: naira(minBid, lang) }));
      return;
    }
    let funded = true;
    if (fund > 0) funded = (await supabaseBrowser.rpc('ad_account_fund', { p_amount: fund })).data?.status === 'Ads.funded';
    setBusy(false);
    if (editId) advertChanged(editId, { title: d.title.trim(), body: d.body.trim() || null, link_url: asLink(d.link) || null, cta: d.cta.trim() || null, image_url: image, category: d.category, pricing: d.pricing, bid, min_age: d.minAge, review_status: res.review_status ?? 'waiting' });
    if (fund > 0 && funded) moneyMoved({ wallet: -fund, adverts: fund }); else reload();
    // Saved either way: from here on it is one of their adverts, so the money is finished there and never sent twice.
    if (!funded && editId) { put({ fund: '' }); setProblem(t('ads_saved_not_funded')); return; }
    setD(EMPTY);
    if (editId) void nav.pop(); else void nav.replace('my_adverts', { sent: funded ? 'yes' : 'unfunded' });
  };

  const chip = { root: styles.chipsRoot, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn };
  const scene = CATEGORIES.find((c) => c.value === d.category)?.scene ?? 'world';
  const preview = (
    <div className={styles.preview}>
      <p className={styles.previewTag}>{t('ads_preview_tag', { name: userData?.usersUsername ?? '' })}</p>
      {image ? <img className={styles.media} src={image} alt="" /> : <div className={styles.media}><FeedScene scene={scene} still /></div>}
      <p className={styles.previewTitle}>{d.title.trim() || t('ads_preview_title')}</p>
      {d.body.trim() && <p className={styles.previewBody}>{d.body.trim()}</p>}
      {d.link.trim() && <span className={styles.previewCta}>{d.cta.trim() || t('earn_ad_visit')}</span>}
    </div>
  );

  const bids = [...new Set([minBid, Math.round(minBid * 1.5), minBid * 2, minBid * 3])];
  const money = (v: string) => v.replace(/[^0-9.]/g, '');
  const steps: Step[] = [
    { id: 'what', name: t('ads_s_what'), title: t('ads_what'), ready: !!d.category, problem: t('ads_p_what'), summary: d.category ? t(`ads_cat_${d.category}`) : '',
      body: <ChoiceTiles<AdCategory> label={t('ads_what')} value={d.category} onPick={(c) => put({ category: c, at: d.category ? d.at : 1 })}
        options={CATEGORIES.map((c) => ({ value: c.value, label: t(`ads_cat_${c.value}`), picture: <FeedScene scene={c.scene} still /> }))} /> },
    { id: 'picture', name: t('ads_s_picture'), title: t('ads_q_picture'), note: t('ads_n_picture'), ready: !picBusy, problem: t('pic_saving'), summary: t(image ? 'ads_picture_added' : 'ads_no_image'),
      body: <PicturePicker value={image} onChange={(url) => put({ image: url ?? '' })} onBusy={setPicBusy} label={t('pic_add')} note={t('pic_add_note')} /> },
    { id: 'words', name: t('ads_s_words'), title: t('ads_q_words'), ready: d.title.trim().length > 0 && linkFine(d.link), problem: t(d.title.trim() ? 'ads_link_bad' : 'ads_p_title'), summary: d.title.trim(),
      body: <div className={styles.section}>
        <TextInput id="ads-title" name="ads-title" label={t('ads_title_label')} hint={t('ads_title_hint')} value={d.title} onChange={(v) => put({ title: v })} maxLength={80} classNames={authFieldClasses('default')} />
        <label className={styles.areaLabel} htmlFor="ads-body">{t('ads_body_label')}</label>
        <textarea id="ads-body" className={styles.area} rows={3} maxLength={300} placeholder={t('ads_body_hint')} value={d.body} onChange={(e) => put({ body: e.target.value })} />
        <Room used={d.body.length} of={300} />
        <TextInput id="ads-link" name="ads-link" label={t('ads_link_label')} hint={t('ads_link_hint')} value={d.link} onChange={(v) => put({ link: v })} maxLength={300} inputMode="url"
          classNames={authFieldClasses(linkFine(d.link) ? 'default' : 'error')} />
        {d.link.trim() && <TextInput id="ads-cta" name="ads-cta" label={t('ads_cta_label')} hint={t('ads_cta_hint')} value={d.cta} onChange={(v) => put({ cta: v })} maxLength={24} classNames={authFieldClasses('default')} />}
      </div> },
    { id: 'who', name: t('ads_s_who'), title: t('ads_q_who'), ready: true, summary: `${d.minAge ? `${d.minAge}+` : t('ads_age_all')}${d.myCountry ? `, ${t('ads_my_country').toLowerCase()}` : ''}`,
      body: <div className={styles.section}>
        <ChoiceChips<number> label={t('ads_age')} options={AGES.map((a) => ({ value: a, label: a === 0 ? t('ads_age_all') : `${a}+` }))} value={d.minAge} onChange={(v) => put({ minAge: v })} helperText={d.minAge >= 18 ? t('ads_age_18') : undefined} classNames={chip} />
        <label className={styles.switchRow}>
          <span className={styles.switchWords}><b>{t('ads_my_country')}</b><span className={styles.sub}>{t('ads_my_country_note')}</span></span>
          <input type="checkbox" role="switch" className={styles.switch} checked={d.myCountry} onChange={(e) => put({ myCountry: e.target.checked })} />
        </label>
      </div> },
    { id: 'pay', name: t('ads_s_pay'), title: t('ads_q_pay'), ready: bid >= minBid, problem: t('ads_bid_low', { min: naira(minBid, lang) }), summary: bid ? `${naira(bid, lang)} ${t(d.pricing === 'view' ? 'ads_each_view' : 'ads_each_tap')}` : '',
      body: <div className={styles.section}>
        <ChoiceTiles<'view' | 'tap'> label={t('ads_q_pay')} value={d.pricing} onPick={(p) => put({ pricing: p, bid: '' })}
          options={(['view', 'tap'] as const).map((p) => ({ value: p, label: t(`ads_pay_${p}`), note: t(`ads_pay_${p}_short`), picture: <FeedScene scene={p === 'view' ? 'tech' : 'world'} still /> }))} />
        <ChoiceChips<number> label={t(d.pricing === 'view' ? 'ads_bid_view' : 'ads_bid_tap')} options={bids.map((b) => ({ value: b, label: naira(b, lang) }))} value={bids.includes(bid) ? bid : null} onChange={(v) => put({ bid: String(v) })} classNames={chip} />
        <TextInput id="ads-bid" name="ads-bid" label={t('ads_own_amount')} hint={t('ads_bid_hint', { min: naira(minBid, lang) })} value={d.bid} onChange={(v) => put({ bid: money(v) })} inputMode="decimal" maxLength={8}
          classNames={authFieldClasses(d.bid && bid < minBid ? 'error' : 'default')} />
      </div> },
    { id: 'money', name: t('ads_s_money'), title: t('ads_q_money'), note: t('ads_n_money'), ready: shortBy === 0 && (fund === 0 || fund >= minFund), said: shortBy > 0,
      problem: shortBy > 0 ? t('ads_short', { amount: naira(shortBy, lang) }) : t('ads_too_small', { min: naira(minFund, lang) }), summary: fund ? naira(fund, lang) : balance > 0 ? t('ads_from_balance', { amount: naira(balance, lang) }) : t('ads_later'),
      body: <div className={styles.section}>
        <ChoiceChips<number> label={t('ads_fund_label')} options={SPEND.filter((s) => s >= minFund).map((s) => ({ value: s, label: naira(s, lang) }))} value={SPEND.includes(fund) ? fund : null} onChange={(v) => put({ fund: String(v) })} classNames={chip} />
        <TextInput id="ads-fund" name="ads-fund" label={t('ads_own_amount')} hint={t('ads_fund_hint', { min: naira(minFund, lang) })} value={d.fund} onChange={(v) => put({ fund: money(v) })} inputMode="decimal" maxLength={9} classNames={authFieldClasses('default')} />
        <div className={styles.reach}>
          <small>{t('ads_reach_about')}</small>
          <b>{reach.toLocaleString(lang)}</b><span>{t(d.pricing === 'view' ? 'ads_reach_views' : 'ads_reach_taps')}</span>
          <small>{t('ads_money_line', { wallet: naira(wallet, lang) })}{balance > 0 ? `. ${t('ads_from_balance', { amount: naira(balance, lang) })}` : ''}</small>
        </div>
        {shortBy > 0 && (
          <div className={styles.short}>
            <p>{t('ads_short', { amount: naira(shortBy, lang) })}{!canAdd && ` ${t('ads_add_soon')}`}</p>
            {canAdd && <button type="button" className={styles.inline} onMouseDown={keepFocus} onClick={() => void nav.push('top_up_page', { amount: shortBy })}>{t('ads_top_up', { amount: naira(shortBy, lang) })}</button>}
          </div>
        )}
      </div> },
  ];

  const back = useStepBack((editId ? d.at !== LAST : d.at > 0) ? d.at : null, () => { if (d.at > 0 && !editId) put({ at: d.at - 1 }); else if (editId && d.at !== LAST) put({ at: LAST }); else void nav.pop(); });
  return (
    <Scaffold appBar={<Header title={title} theme={theme} onBack={back} position="static" />}>
      {editId && !filled.current && !editing ? <div className={styles.page}><div className={styles.skeleton} aria-hidden="true" /></div> : (
        <Steps error={problem} steps={steps} at={d.at} onAt={(at) => put({ at })} preview={preview} lastTitle={t(editId ? 'ads_l_edit' : 'ads_l_new')} lastNote={t('ads_rules')}
          finish={{ label: t(editId ? 'ads_save' : 'ads_send'), run: () => void save() }} finishing={busy} blocked={picBusy}>
        </Steps>
      )}
    </Scaffold>
  );
}
