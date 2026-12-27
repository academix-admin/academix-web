import FeedScene from '@/components/FeedScene/FeedScene';
import { useLanguage } from '@/context/LanguageContext';
import { BankBadge, Check } from '../../payment-stack/payment-ui/payment-ui';
import { places } from './pay-account';
import styles from './new-profile-page.module.css';

/** The account as a card, filling in: its bank, the number in its places, and the name the bank answered. */
export default function AccountCard({ bank, number, places: of, holder, use, live = false }: { bank?: string | null; number?: string; places?: number; holder?: string | null; use: string; live?: boolean }) {
  const { t } = useLanguage();
  return (
    <article className={styles.card} data-found={!!holder}>
      <div className={styles.cardPicture} aria-hidden="true"><FeedScene scene="money" live={live} still /></div>
      <span className={styles.cardUse}>{use}</span>
      <div className={styles.cardWords}>
        <span className={styles.cardBank}>{bank && <BankBadge name={bank} size="sm" />}{bank ?? t('pa_your_bank')}</span>
        {number !== undefined && <b>{of ? number.padEnd(of, '•') : places(number)}</b>}
        {holder !== undefined && <span className={styles.cardName}>{holder ? <><Check />{holder}</> : t('pa_name_here')}</span>}
      </div>
    </article>
  );
}
