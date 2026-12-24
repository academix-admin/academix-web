'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import { Scaffold, useNav, useLocation, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips } from '@academix-admin/forms';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { useAdDashboard, naira, amount, type AdCategory } from './use-ad-dashboard';
import styles from './ads.module.css';

/**
 * Advertise (_ads_01; owner 24 Dec 2026: "even student could or any user could advert"). One page: what it is, the
 * advert itself (with the preview players will see), who sees it (age limits, my country), how to pay (per completed
 * view or per tap, own bid), and the money. Short on money? "Top up" opens the top up INSIDE this stack with the amount
 * needed, and coming back re-reads the wallet: no switching tabs (owner: "someone should not want to pay... too much step").
 * Params: { id } to change an advert (loaded from the dashboard, the database copy).
 */

// A tap on a button just below a focused field loses its click on phones: the field's blur changes the page between
// press and release (navigation-stack's keyboard handling; USAGE_PATTERN Gaps). Keeping focus keeps the page still.
const keepFocus = (e: React.MouseEvent) => e.preventDefault();

const CATEGORIES: AdCategory[] = ['game', 'app', 'website', 'socials', 'product', 'event'];
const AGES = [0, 13, 16, 18] as const;

export default function AdvertisePage() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const location = useLocation();
  const editId = (location?.params?.id as string | undefined) ?? null;
  nav.title(t(editId ? 'ads_edit_title' : 'ads_new_title'));
  const { data, reload } = useAdDashboard();
  usePageLifecycle(nav, { onResume: reload }, [reload]);   // back from a top up: the wallet is read again

  const [category, setCategory] = useState<AdCategory | null>(null);
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [link, setLink] = useState('');
  const [cta, setCta] = useState('');
  const [image, setImage] = useState('');
  const [minAge, setMinAge] = useState<number>(0);
  const [myCountry, setMyCountry] = useState(false);
  const [pricing, setPricing] = useState<'view' | 'tap'>('view');
  const [bid, setBid] = useState('');
  const [fund, setFund] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ text: string; good: boolean } | null>(null);

  // An edit opens from the dashboard's copy, once.
  const filled = useRef(false);
  const editing = useMemo(() => (editId && data ? data.adverts.find((a) => a.campaign_id === editId) ?? null : null), [editId, data]);
  useEffect(() => {
    if (!editing || filled.current) return;
    filled.current = true;
    setCategory(editing.category); setTitle(editing.title); setBody(editing.body ?? ''); setLink(editing.link_url ?? '');
    setCta(editing.cta ?? ''); setImage(editing.image_url ?? ''); setMinAge(editing.min_age); setMyCountry(!!editing.countries?.length);
    setPricing(editing.pricing); setBid(String(editing.bid));
  }, [editing]);

  const minBid = pricing === 'view' ? data?.min_bid_view ?? 10 : data?.min_bid_tap ?? 20;
  const bidNum = Number(bid) || 0;
  const fundNum = Number(fund) || 0;
  const wallet = data?.wallet ?? 0;
  const adBalance = Number(data?.account.balance ?? 0);
  const shortBy = Math.max(0, Math.ceil(fundNum - wallet));
  const results = bidNum > 0 ? Math.floor((adBalance + fundNum) / bidNum) : 0;
  const linkOk = !link || /^https:\/\//i.test(link.trim());
  const ready = !!category && title.trim().length > 0 && bidNum >= minBid && linkOk && !busy && shortBy === 0
    && (fundNum === 0 || fundNum >= (data?.min_fund ?? 500));

  const save = async () => {
    if (!ready) return;
    setBusy(true); setMessage(null);
    const countries = myCountry && userData?.countryId ? [userData.countryId] : null;
    const { data: res, error } = await supabaseBrowser.rpc('advert_my_save', { p: {
      campaign_id: editId, title: title.trim(), body: body.trim() || null, link_url: link.trim() || null, cta: cta.trim() || null,
      image_url: image.trim() || null, category, pricing, bid: bidNum, min_age: minAge, countries,
      placement: pricing === 'tap' ? 'home_banner' : 'rewarded',
    } });
    if (error || res?.status !== 'Ads.saved') {
      setBusy(false);
      setMessage({ text: t(res?.status === 'Ads.bid_too_low' ? 'ads_bid_low' : 'ads_save_failed', { min: naira(minBid, lang) }), good: false });
      return;
    }
    if (fundNum > 0) {
      const { data: f } = await supabaseBrowser.rpc('ad_account_fund', { p_amount: fundNum });
      if (f?.status !== 'Ads.funded') {
        setBusy(false); reload();
        setMessage({ text: t('ads_saved_not_funded'), good: false });
        return;
      }
    }
    setBusy(false); setFund(''); reload();
    setMessage({ text: t(res.review_status === 'waiting' ? 'ads_sent' : 'ads_saved'), good: true });
    if (!editId) void nav.replace('my_adverts', {});
  };

  const chip = { root: styles.chipsRoot, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn };

  return (
    <Scaffold appBar={<Header title={t(editId ? 'ads_edit_title' : 'ads_new_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <div className={styles.split}>
          <div className={styles.form}>
            <section className={styles.section}>
              <ChoiceChips<AdCategory> label={t('ads_what')} options={CATEGORIES.map((c) => ({ value: c, label: t(`ads_cat_${c}`) }))}
                value={category} onChange={setCategory} classNames={chip} />
            </section>

            <section className={styles.section} aria-labelledby="ads-advert">
              <h2 id="ads-advert" className={styles.h2}>{t('ads_advert')}</h2>
              <TextInput id="ads-title" name="ads-title" label={t('ads_title_label')} value={title} onChange={setTitle} maxLength={80} classNames={authFieldClasses('default')} />
              <TextInput id="ads-body" name="ads-body" label={t('ads_body_label')} hint={t('ads_body_hint')} value={body} onChange={setBody} maxLength={300} classNames={authFieldClasses('default')} />
              <TextInput id="ads-link" name="ads-link" label={t('ads_link_label')} hint={linkOk ? t('ads_link_hint') : t('ads_link_bad')} value={link}
                onChange={setLink} maxLength={300} inputMode="url" classNames={authFieldClasses(linkOk ? 'default' : 'error')} />
              <TextInput id="ads-cta" name="ads-cta" label={t('ads_cta_label')} hint={t('ads_cta_hint')} value={cta} onChange={setCta} maxLength={24} classNames={authFieldClasses('default')} />
              <TextInput id="ads-image" name="ads-image" label={t('ads_image_label')} hint={t('ads_image_hint')} value={image} onChange={setImage} maxLength={500} inputMode="url" classNames={authFieldClasses('default')} />
            </section>

            <section className={styles.section} aria-labelledby="ads-who">
              <h2 id="ads-who" className={styles.h2}>{t('ads_who')}</h2>
              <ChoiceChips<number> label={t('ads_age')} options={AGES.map((a) => ({ value: a, label: a === 0 ? t('ads_age_all') : `${a}+` }))}
                value={minAge} onChange={setMinAge} helperText={minAge >= 18 ? t('ads_age_18') : undefined} classNames={chip} />
              <label className={styles.switchRow}>
                <span className={styles.switchWords}><b>{t('ads_my_country')}</b><span className={styles.sub}>{t('ads_my_country_note')}</span></span>
                <input type="checkbox" role="switch" className={styles.switch} checked={myCountry} onChange={(e) => setMyCountry(e.target.checked)} />
              </label>
            </section>

            <section className={styles.section} aria-labelledby="ads-pay">
              <h2 id="ads-pay" className={styles.h2}>{t('ads_pay')}</h2>
              <div className={styles.choices} role="radiogroup" aria-labelledby="ads-pay">
                {(['view', 'tap'] as const).map((p) => (
                  <button key={p} type="button" role="radio" aria-checked={pricing === p} className={`${styles.choice} ${pricing === p ? styles.choiceOn : ''}`}
                    onClick={() => setPricing(p)}>
                    <span className={styles.dot} aria-hidden="true" />
                    <span className={styles.choiceWords}>
                      <span className={styles.choiceTitle}>{t(`ads_pay_${p}`)}</span>
                      <span className={styles.choiceNote}>{t(`ads_pay_${p}_note`, { min: naira(p === 'view' ? data?.min_bid_view ?? 10 : data?.min_bid_tap ?? 20, lang) })}</span>
                    </span>
                  </button>
                ))}
              </div>
              <TextInput id="ads-bid" name="ads-bid" label={t(pricing === 'view' ? 'ads_bid_view' : 'ads_bid_tap')} hint={t('ads_bid_hint', { min: naira(minBid, lang) })}
                value={bid} onChange={(v) => setBid(v.replace(/[^0-9.]/g, ''))} inputMode="decimal" maxLength={8}
                classNames={authFieldClasses(bid && bidNum < minBid ? 'error' : 'default')} />
            </section>

            <section className={styles.section} aria-labelledby="ads-money">
              <h2 id="ads-money" className={styles.h2}>{t('ads_money')}</h2>
              <div className={styles.money}>
                <p className={styles.moneyBig}><CurrencySymbol size={26} /> {amount(adBalance, lang)}</p>
                <p className={styles.moneyLine}>{t('ads_money_line', { wallet: naira(wallet, lang) })}</p>
              </div>
              <TextInput id="ads-fund" name="ads-fund" label={t('ads_fund_label')} hint={t('ads_fund_hint', { min: naira(data?.min_fund ?? 500, lang) })}
                value={fund} onChange={(v) => setFund(v.replace(/[^0-9.]/g, ''))} inputMode="decimal" maxLength={9} classNames={authFieldClasses('default')} />
              {shortBy > 0 && (
                <div className={styles.short}>
                  <p>{t('ads_short', { amount: naira(shortBy, lang) })}</p>
                  <button type="button" className={styles.inline} onMouseDown={keepFocus} onClick={() => void nav.push('top_up_page', { amount: shortBy })}>
                    {t('ads_top_up', { amount: naira(shortBy, lang) })}
                  </button>
                </div>
              )}
              {bidNum >= minBid && (adBalance + fundNum) > 0 && <p className={styles.sub}>{t(pricing === 'view' ? 'ads_reach_view' : 'ads_reach_tap', { n: results.toLocaleString(lang) })}</p>}
            </section>

            {message && <p className={message.good ? styles.good : styles.problem} role="status">{message.text}</p>}
            <button type="button" className={styles.primary} disabled={!ready} onMouseDown={keepFocus} onClick={() => void save()}>
              {busy ? t('ads_saving') : editId ? t('ads_save') : t('ads_send')}
            </button>
            <p className={styles.sub}>{t('ads_rules')}</p>
          </div>

          <aside className={styles.aside} aria-label={t('ads_preview')}>
            <div className={styles.preview}>
              <p className={styles.previewTag}>{t('ads_preview_tag', { name: userData?.usersUsername ?? '' })}</p>
              {image.trim() ? <img className={styles.media} src={image.trim()} alt="" /> : <div className={styles.media}>{t('ads_no_image')}</div>}
              <p className={styles.previewTitle}>{title.trim() || t('ads_preview_title')}</p>
              {body.trim() && <p className={styles.previewBody}>{body.trim()}</p>}
              {link.trim() && <span className={styles.previewCta}>{cta.trim() || t('earn_ad_visit')}</span>}
            </div>
            <p className={styles.sub}>{pricing === 'view' ? t('ads_preview_view', { earn: naira(bidNum * 0.6, lang) }) : t('ads_preview_tap')}</p>
          </aside>
        </div>
      </div>
    </Scaffold>
  );
}
