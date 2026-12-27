'use client';

import { SelectionViewer } from '@academix-admin/selection-viewer';
import { useLanguage } from '@/context/LanguageContext';
import DialogCancel from '@/components/DialogCancel';
import PageLoading from '@/components/Skeleton/PageLoading';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import { CheckIcon } from '@/components/Icons/Icons';
import styles from './PickerSheet.module.css';

type SelectionState = 'initial' | 'loading' | 'empty' | 'error' | 'data';

/**
 * A searchable "choose one" sheet (ACADEMIX_PLAN 5.4 shared pieces), our SelectionViewer set up once:
 * token colours, translated search / loading / empty / error, Back closes it (historyRoute). Pages
 * hand it rows (`PickerRow`) and a state; they do not restyle the viewer.
 */
export default function PickerSheet({
  id,
  isOpen,
  onClose,
  historyRoute,
  title,
  searchPlaceholder,
  onSearch,
  state,
  onRetry,
  short = false,
  children,
}: {
  id: string;
  isOpen: boolean;
  onClose: () => void;
  historyRoute: string;
  title: string;
  searchPlaceholder?: string;
  onSearch?: (query: string) => void;
  state: SelectionState;
  onRetry: () => void;
  /** Two or three choices: a low sheet. */
  short?: boolean;
  children: React.ReactNode;
}) {
  const { t } = useLanguage();
  return (
    <SelectionViewer
      historyRoute={historyRoute}
      id={id}
      isOpen={isOpen}
      onClose={onClose}
      titleProp={{ text: title, textColor: 'var(--ink)' }}
      cancelButton={{ position: 'right', onClick: onClose, view: <DialogCancel />, ariaLabel: t('close_text') }}
      searchProp={
        onSearch
          ? {
              text: searchPlaceholder ?? t('search'),
              onChange: onSearch,
              background: 'var(--sunken)',
              textColor: 'var(--ink)',
              padding: { l: '4px', r: '4px', t: '0px', b: '0px' },
              autoFocus: false,
            }
          : undefined
      }
      loadingProp={{ view: <PageLoading onRetry={onRetry} /> }}
      noResultProp={{ view: <NoResultsView text={t('picker_empty')} buttonText={t('try_again')} onButtonClick={onRetry} /> }}
      errorProp={{ view: <ErrorView text={t('picker_failed')} buttonText={t('try_again')} onButtonClick={onRetry} /> }}
      layoutProp={{
        gapBetweenHandleAndTitle: '16px',
        gapBetweenTitleAndSearch: '8px',
        gapBetweenSearchAndContent: '12px',
        backgroundColor: 'var(--bg)',
        handleColor: 'var(--line)',
        handleWidth: '48px',
        maxWidth: '640px',
      }}
      childrenDirection="vertical"
      snapPoints={[0, 1]}
      initialSnap={1}
      minHeight={short ? '34dvh' : '65dvh'}
      maxHeight={short ? '60dvh' : '90dvh'}
      closeThreshold={0.2}
      selectionState={state}
      zIndex={1000}
    >
      {children}
    </SelectionViewer>
  );
}

/** One choice in a PickerSheet: its picture (`ChoiceMark`: never words alone), a title, a line under it, a check when chosen. */
export function PickerRow({
  title,
  detail,
  mark,
  selected = false,
  onClick,
}: {
  title: string;
  detail?: string;
  mark: React.ReactNode;
  selected?: boolean;
  onClick: () => void;
}) {
  return (
    <button type="button" className={styles.row} aria-pressed={selected} onClick={onClick}>
      {mark}
      <span className={styles.words}>
        <span className={styles.title}>{title}</span>
        {detail && <span className={styles.detail}>{detail}</span>}
      </span>
      {selected && (
        <span className={styles.check} aria-hidden="true">
          <CheckIcon />
        </span>
      )}
    </button>
  );
}
