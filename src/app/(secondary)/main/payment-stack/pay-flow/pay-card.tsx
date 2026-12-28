import type { ReactNode } from 'react';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import FeedScene, { type SceneKey } from '@/components/FeedScene/FeedScene';
import { useLanguage } from '@/context/LanguageContext';
import { money } from '../payment-ui/payment-ui';
import type { Sum } from './pay-money';
import { placePicture, type Place } from '@/lib/place-pictures';
import styles from './pay-flow.module.css';

export const coinsText = (n: number, lang: string) => n.toLocaleString(lang, { maximumFractionDigits: 2 });
export const Coins = ({ n, size = 26 }: { n: number; size?: number }) => { const { lang } = useLanguage(); return <><CurrencySymbol size={size} />{coinsText(n, lang)}</>; };

/** The bright card a page about money or safety stands on. */
export const PictureCard = ({ children, live = false, scene = 'money', place }: { children: ReactNode; live?: boolean; scene?: SceneKey; place?: Place }) => (
  <article className={styles.card}><div className={styles.cardPicture} aria-hidden="true">{/* eslint-disable-next-line @next/next/no-img-element -- our own drawing */}{place ? <img src={placePicture(place)} alt="" /> : <FeedScene scene={scene} live={live} still />}</div>{children}</article>
);

/** What leaves and what arrives, the fee said where it is charged. */
export default function PayCard({ buy, sum, currency, rate, live = false }: { buy: boolean; sum: Sum; currency: string; rate: number; live?: boolean }) {
  const { t, lang } = useLanguage();
  const cash = (n: number) => money(currency, n, lang), inCoins = (n: number) => coinsText(n, lang);
  const fee = !sum.fee ? t('am_no_fee') : buy ? t('am_with_fee', { amount: cash(sum.amount), fee: cash(sum.fee) }) : t('am_with_fee', { amount: inCoins(sum.coins), fee: inCoins(Math.max(0, sum.taken - sum.coins)) });
  return (
    <PictureCard live={live}>
      <dl className={styles.sums}>
        <div><dt>{t(buy ? 'payx_you_pay' : 'payx_coins_used')}</dt><dd>{buy ? cash(sum.total) : <Coins n={sum.taken} />}</dd><small>{fee}</small></div>
        <div className={styles.gets}><dt>{t(buy ? 'payx_you_get' : 'payx_you_receive')}</dt><dd>{buy ? <Coins n={sum.coins} size={34} /> : cash(sum.amount)}</dd><small>{t('wallet_rate_line', { cur: currency, rate: rate.toLocaleString(lang, { maximumFractionDigits: 4 }) })}</small></div>
      </dl>
    </PictureCard>
  );
}
