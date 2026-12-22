'use client';

import { QRCodeSVG } from 'qrcode.react';
import { BottomViewer } from '@academix-admin/bottom-viewer';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import DialogCancel from '@/components/DialogCancel';
import styles from './quiz-share-sheet.module.css';

interface QuizShareSheetProps {
  /** The history entry name, so Back closes the sheet. One per place it opens from. */
  historyRoute: string;
  id: string;
  isOpen: boolean;
  onClose: () => void;
  code: string;
  onCopy: () => void;
}

/**
 * A quiz's code to share (5.4c): a title, how friends use it, the QR, and the code with Copy inside
 * its box. Opened from an open quiz card and from your active quiz card, so both read the same.
 */
export default function QuizShareSheet({ historyRoute, id, isOpen, onClose, code, onCopy }: QuizShareSheetProps) {
  const { theme } = useTheme();
  const { t } = useLanguage();
  return (
    <BottomViewer
      historyRoute={historyRoute}
      id={id}
      isOpen={isOpen}
      onClose={onClose}
      cancelButton={{ position: 'right', onClick: onClose, view: <DialogCancel /> }}
      layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px' }}
      closeThreshold={0.2}
      zIndex={1000}
    >
      <div className={styles.sheet}>
        <h3 className={styles.title}>{t('oq_share_title')}</h3>
        <p className={styles.body}>{t('oq_share_body')}</p>
        <div className={styles.qr}>
          <QRCodeSVG value={code} size={200} level="H" includeMargin
            fgColor={theme === 'light' ? '#000000' : '#ffffff'} bgColor={theme === 'light' ? '#ffffff' : '#121212'} />
        </div>
        <div className={styles.codeBox}>
          <span className={styles.code}>{code}</span>
          <button type="button" className={styles.copy} onClick={onCopy}>{t('vtx_copy')}</button>
        </div>
      </div>
    </BottomViewer>
  );
}
