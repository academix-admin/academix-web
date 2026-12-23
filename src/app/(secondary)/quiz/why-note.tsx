import styles from './[poolsId]/page.module.css';

/**
 * Why the answer is right, and where that comes from (ACADEMIX_PLAN 5.4e rule 1), under a practice
 * answer. Draws nothing when the question has no explanation yet. A source that is a web link opens in
 * a new tab; a book and page is shown as written.
 */
export default function WhyNote({ explanation, source, t }: {
  explanation?: string | null;
  source?: string | null;
  t: (key: string, vars?: Record<string, string>) => string;
}) {
  if (!explanation) return null;
  const src = source?.trim() ?? '';
  const link = /^https?:\/\/\S+$/i.test(src);
  return (
    <div className={styles.why}>
      <p className={styles.whyText}>{explanation}</p>
      {src && (
        <p className={styles.whySource}>
          {t('qv_source')}{' '}
          {link ? <a href={src} target="_blank" rel="noopener noreferrer nofollow">{src.replace(/^https?:\/\//i, '')}</a> : src}
        </p>
      )}
    </div>
  );
}
