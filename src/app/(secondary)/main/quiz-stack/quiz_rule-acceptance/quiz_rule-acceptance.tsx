'use client';

import { useState, useCallback, useEffect } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from './quiz_rule-acceptance.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { BottomViewer, useBottomController } from "@academix-admin/bottom-viewer";
import Rules from '@/app/(public)/rules/page';
import DialogCancel from '@/components/DialogCancel';
import { resolvedParams } from '@/utils/resolved-params';


interface QuizRuleAcceptanceProps {}

export default function QuizRuleAcceptance({ }: QuizRuleAcceptanceProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang, tNode } = useLanguage();

  // Correctly destructure all values from useBottomController
  const [bottomViewerId, bottomController, bottomIsOpen, setBottomIsOpen, bottomRef] = useBottomController();

  // Handle acceptance click
  const handleAcceptanceClick = useCallback((e: React.MouseEvent) => {
    if (bottomController.isEventFromSheet(e)) {
      return; // Ignore clicks from the sheet
    }

    if (!bottomIsOpen) {
      setBottomIsOpen(true);
    }
  }, [bottomIsOpen, setBottomIsOpen]);

  const handleClose = useCallback(() => {
    setBottomIsOpen(false); // Use setBottomIsOpen to close
  }, [setBottomIsOpen]);

  return (
    <div
      role="button"
      tabIndex={0}
      onClick={handleAcceptanceClick}
      onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') handleAcceptanceClick(e as any); }}
      className={`${applyTheme(styles, 'historyContainer')}`}>
      <span className={styles.textContent}>
        <span className={styles.rowTitle}>{t('qc_rules')}</span>
        <span className={styles.rowBody}>{t('qc_rules_body')}</span>
      </span>
        <svg className={styles.chevron} width="20" height="20" viewBox="0 0 24 24" aria-hidden="true">
          <path d="M9 6l6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
        </svg>


      <BottomViewer
        historyRoute="quiz-rules"
        id={bottomViewerId}
        isOpen={bottomIsOpen}
        onClose={handleClose}
        // detent='full'
        cancelButton={{
          position: "right",
          onClick: handleClose,
          view: <DialogCancel />
        }}
        layoutProp={{
          backgroundColor: 'var(--bg)',
          handleColor: "#888",
          handleWidth: "48px",
          maxWidth: '800px',
          maxHeight: '88dvh'
        }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        <Rules searchParams={resolvedParams({ req: 'quiz' })} />
      </BottomViewer>

    </div>
  );
}