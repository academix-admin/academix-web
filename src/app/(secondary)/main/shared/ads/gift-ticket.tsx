import type { ReactNode } from 'react';
import FeedScene from '@/components/FeedScene/FeedScene';
import { useLanguage } from '@/context/LanguageContext';
import { naira } from './use-ad-dashboard';
import styles from './gift.module.css';

const SCENES = ['music', 'football', 'food', 'science', 'nigeria', 'nature', 'tech'];
/** Each code keeps its own picture. */
const sceneFor = (code: string) => SCENES[[...code].reduce((s, c) => s + c.charCodeAt(0), 0) % SCENES.length];

/** A gift code as something worth sending: its picture, what each person gets, the code itself, and how many took it. */
export default function GiftTicket({ code, unit, message, claims, people, state, over = false, live = false, children }: {
  code: string; unit: number; message?: string | null; claims?: number; people: number; state?: string; over?: boolean; live?: boolean; children?: ReactNode;
}) {
  const { t, lang } = useLanguage();
  return (
    <article className={styles.ticket} data-over={over}>
      <div className={styles.face}>
        <div className={styles.picture} aria-hidden="true"><FeedScene scene={sceneFor(code || 'GIFT')} live={live && !over} still /></div>
        {state && <span className={styles.state}>{state}</span>}
        <div className={styles.words}>
          <span>{t('gift_each', { amount: naira(unit, lang) })}</span>
          <b>{code || t('gift_code_auto')}</b>
          {message && <p>{message}</p>}
        </div>
      </div>
      <div className={styles.foot}>
        {claims === undefined ? <span className={styles.count}>{t(people === 1 ? 'gift_for_one' : 'gift_for', { n: people.toLocaleString(lang) })}</span> : (
          <>
            <span className={styles.count}>{t('gift_took', { claims: claims.toLocaleString(lang), max: people.toLocaleString(lang) })}</span>
            <i className={styles.track} aria-hidden="true"><i style={{ width: `${people ? Math.min(100, (claims / people) * 100) : 0}%` }} /></i>
          </>
        )}
        {children}
      </div>
    </article>
  );
}
