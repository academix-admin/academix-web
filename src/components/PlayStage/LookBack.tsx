'use client';

import { useLanguage } from '@/context/LanguageContext';
import { CheckIcon, CloseIcon } from '@/components/Icons/Icons';
import styles from './LookBack.module.css';

/** The round just played, with its answers: under a free round's score, and under a maker's own try of their challenge. */
export default function LookBack({ items }: { items: { id: string; question: string; answer: string; right: boolean }[] }) {
  const { t } = useLanguage();
  return (
    <section className={styles.look} aria-labelledby="look-back">
      <h2 id="look-back">{t('pp_look_back')}</h2>
      <ol>
        {items.map((x) => (
          <li key={x.id} data-right={x.right}>
            {x.right ? <CheckIcon size={20} label={t('qp_right')} /> : <CloseIcon size={20} label={t('pr_not_quite')} />}
            <span>{x.question}<b>{x.answer}</b></span>
          </li>
        ))}
      </ol>
    </section>
  );
}
