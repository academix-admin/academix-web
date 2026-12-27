'use client';

import { useCallback, useState, type ReactNode } from 'react';
import { SearchViewer } from '@academix-admin/search-viewer';
import type { SearchResult } from '@academix-admin/search-viewer';
import { useLanguage } from '@/context/LanguageContext';
import PageLoading from '@/components/Skeleton/PageLoading';
import ErrorView from '@/components/ErrorView/ErrorView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import { findPages, once, type FindCursor, type Reader } from './find-pages';
import type { Lists } from './mine-others';

/**
 * Finding one by name in the library, a category's topics or a topic's questions: what is already held at once, then the server's
 * answer, a page at a time as it is scrolled.
 */
export default function FindIn<T>({ name, id, isOpen, onClose, held, words, idOf, kinds, read, label, none, children }: {
  /** For the page's own history entry. */
  name: string;
  id: string; isOpen: boolean; onClose: () => void;
  held: Lists<T> | null; words: (one: T) => string; idOf: (one: T) => string;
  kinds: string[]; read: Reader<T>;
  label: string; none: string;
  children: (found: T[]) => ReactNode;
}) {
  const { t } = useLanguage();
  const [found, setFound] = useState<SearchResult<T>[]>([]);
  const here = useCallback((text: string) => {
    const all = held ? once([...held.yours, ...held.others], idOf) : [], q = text.trim().toLowerCase();
    return q ? all.filter((x) => words(x).toLowerCase().includes(q)) : all;
    // eslint-disable-next-line react-hooks/exhaustive-deps -- words and idOf only read a field
  }, [held]);
  return (
    <SearchViewer<T, FindCursor>
      historyRoute={`search:${name}`} id={id} isOpen={isOpen} onClose={onClose} debounceMs={350} minQueryLength={1}
      onInitialData={here} localDataDeps={[held]} queryData={findPages(kinds, read, idOf)} onRemoveDuplicateBy={idOf} onResult={setFound}
      searchProp={{ text: label, textColor: 'var(--ink)', autoFocus: true, background: 'var(--sunken)', padding: { l: '4px', r: '4px', t: '0px', b: '0px' } }}
      loadingProp={{ view: <PageLoading /> }}
      noResultProp={{ view: <NoResultsView text={none} /> }}
      errorProp={{ view: <ErrorView text={t('cf_load_failed')} /> }}
      layoutProp={{ gapBetweenSearchAndContent: '12px', searchBackground: 'var(--bg)', maxWidth: '1000px' }}
      childrenDirection="vertical"
    >
      {children(found.map((r) => r.data))}
    </SearchViewer>
  );
}
