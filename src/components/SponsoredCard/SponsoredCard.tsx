'use client';

import { useEffect, useRef, useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import styles from './SponsoredCard.module.css';

/**
 * A sponsored advert in a placement (ACADEMIX_PLAN 5.4n, _earn_01/_ads_01): the home banner, the Tonight sponsor, or
 * between rounds (shown on the result page after a game, never during play). One view is recorded when it appears;
 * a tap opens the advertiser's link in the tap itself (never blocked) and records the tap, which is what a pay-per-tap
 * advertiser pays for. Nothing is drawn when no advert fits: the page looks as it did.
 */

type Ad = { view_id: string; advertiser: string; title: string; body: string | null; image_url: string | null; link_url: string | null; cta: string | null };

export default function SponsoredCard({ placement, variant = 'card' }: { placement: 'home_banner' | 'tonight_sponsor' | 'between_rounds'; variant?: 'card' | 'line' }) {
  const { t } = useLanguage();
  const [ad, setAd] = useState<Ad | null>(null);
  const asked = useRef(false);

  useEffect(() => {
    if (asked.current) return;          // one view per appearance, not per render
    asked.current = true;
    void supabaseBrowser.rpc('advert_next', { p_placement: placement }).then(({ data }) => {
      if (data?.status === 'Advert.ok') setAd(data as Ad);
    });
  }, [placement]);

  if (!ad) return null;
  const open = () => {
    if (ad.link_url) window.open(ad.link_url, '_blank', 'noopener');
    void supabaseBrowser.rpc('advert_click', { p_view: ad.view_id });
  };

  if (variant === 'line') {
    return (
      <button type="button" className={styles.line} onClick={open} disabled={!ad.link_url}>
        <span className={styles.tag}>{t('ad_sponsored_by', { name: ad.advertiser })}</span>
        <span className={styles.lineTitle}>{ad.title}</span>
      </button>
    );
  }
  return (
    <aside className={styles.card} aria-label={t('ad_sponsored')}>
      <button type="button" className={styles.hit} onClick={open} disabled={!ad.link_url}>
        {ad.image_url && <img className={styles.media} src={ad.image_url} alt="" />}
        <span className={styles.words}>
          <span className={styles.tag}>{t('ad_sponsored')} · {ad.advertiser}</span>
          <span className={styles.title}>{ad.title}</span>
          {ad.body && <span className={styles.body}>{ad.body}</span>}
        </span>
        {ad.link_url && <span className={styles.cta}>{ad.cta || t('earn_ad_visit')}</span>}
      </button>
    </aside>
  );
}
