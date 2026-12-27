import { useLanguage } from '@/context/LanguageContext';
import FeedScene from '@/components/FeedScene/FeedScene';
import { topicScene } from '@/lib/feed/topic-scene';
import type { Item } from './translation';
import styles from './translate.module.css';

/** What it says in the first language, on its picture. */
export default function SourceCard({ item, all = false }: { item: Item; all?: boolean }) {
  const { t } = useLanguage(), s = item.source;
  return (
    <section className={styles.card} lang={item.from} aria-label={item.from_name}>
      <div className={styles.picture} aria-hidden="true"><FeedScene scene={topicScene(`${s.in ?? ''} ${s.text}`)} live still /></div>
      <span className={styles.kind}>{item.kind === 'question' ? s.in || t('tr_k_question') : t(item.kind === 'topic' ? 'tr_k_topic' : 'tr_k_category')}</span>
      <h2>{s.text}</h2>
      {all && s.options.length > 0 && <ul>{s.options.map((o) => <li key={o.id}>{o.text}</li>)}</ul>}
      {all && s.why && <p>{s.why}</p>}
    </section>
  );
}
