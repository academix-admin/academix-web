import type { ReactNode } from 'react';
import { CheckIcon, CloseIcon } from '@/components/Icons/Icons';
import { stageLook } from '@/components/PlayStage/PlayStage';
import styles from '@/components/PlayStage/PlayStage.module.css';

/**
 * After a practice answer: what became of it, why the answer is right and where that comes from (ACADEMIX_PLAN 5.4e rule 1), then the
 * way on (`children`). A source that is a web link opens in a new tab; a book and page is shown as written.
 */
export default function WhyNote({ right, words, explanation, source, t, children }: {
  right: boolean;
  words: string;
  explanation?: string | null;
  source?: string | null;
  t: (key: string, vars?: Record<string, string>) => string;
  children: ReactNode;
}) {
  const src = source?.trim() ?? '';
  const link = /^https?:\/\/\S+$/i.test(src);
  return (
    <div className={stageLook.learn}>
      <strong className={right ? styles.good : undefined}>{right ? <CheckIcon size={24} /> : <CloseIcon size={24} />}{words}</strong>
      {explanation && <p>{explanation}</p>}
      {explanation && src && (
        <p className={stageLook.source}>
          {t('qv_source')}{' '}
          {link ? <a href={src} target="_blank" rel="noopener noreferrer nofollow">{src.replace(/^https?:\/\//i, '')}</a> : src}
        </p>
      )}
      {children}
    </div>
  );
}
