'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from './quiz-details-viewer.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { UserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import { BottomViewer, useBottomController } from "@academix-admin/bottom-viewer";
import DialogCancel from '@/components/DialogCancel';
import { QRCodeSVG } from 'qrcode.react';
import Image from 'next/image';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from '@/lib/stacks/user-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';

interface QuizDetailsViewerProps {
  topicsModel: UserDisplayQuizTopicModel;
}

export default function QuizDetailsViewer({ topicsModel }: QuizDetailsViewerProps) {
  const { theme, applyTheme } = useTheme();
  const { t } = useLanguage();
  const { userData } = useUserData();
  const [codeBottomViewerId, codeBottomController, codeBottomIsOpen] = useBottomController();
  const [userImageError, setUserImageError] = useState(false);
  const [isFollowed, setIsFollowed] = useState(topicsModel.creatorIsFollowed);
  const [isFollowLoading, setIsFollowLoading] = useState(false);
  const [isPersonalised, setIsPersonalised] = useState(topicsModel.topicIsPersonalised);
  const [isPersonalisedLoading, setIsPersonalisedLoading] = useState(false);
  const errorDialog = useDialog();
  const { showToast, ToastComponent } = useTopViewer();

  const handleCopyCode = async () => {
    if (!topicsModel.quizPool?.poolsCode) return;

    try {
      await copyToClipboard(topicsModel.quizPool.poolsCode);
      showToast(t('code_copied') || 'Code copied to clipboard', 'success');
      codeBottomController.close();
    } catch (err) {
      console.error('Failed to copy code:', err);
      showToast(t('copy_failed') || 'Failed to copy code', 'error');
    }
  };

  const handleFollowToggle = async () => {
    if (!userData?.usersId || isFollowLoading) return;

    setIsFollowLoading(true);
    try {
      // No p_user_id: the RPC derives the acting user from auth.uid() server-side, so identity
      // cannot be expressed (or spoofed) by the client at all. See §2.5 server-authoritative identity.
      const { data, error } = await supabaseBrowser.rpc('change_creator_follow_status', {
        p_creator_id: topicsModel.creatorId
      });
      
      if (error || data?.error) throw data?.error ?? error;

      const status = data?.status;
      if (status === 'FollowStatus.followed') {
        setIsFollowed(true);
      } else if (status === 'FollowStatus.unfollowed') {
        setIsFollowed(false);
      }
    } catch (err) {
      console.error('Failed to toggle follow status:', err);
      errorDialog.open(
        <div style={{ textAlign: 'center' }}>
          <p>{t('error_occurred')}</p>
        </div>
      );
    } finally {
      setIsFollowLoading(false);
    }
  };

  const handlePersonalisedToggle = async () => {
    if (!userData?.usersId || isPersonalisedLoading) return;

    setIsPersonalisedLoading(true);
    try {
      // No p_user_id — identity comes from auth.uid() server-side (see the follow handler above).
      const { data, error } = await supabaseBrowser.rpc('change_topic_personalised_status', {
        p_topic_id: topicsModel.topicsId
      });
      
      if (error || data?.error) throw data?.error ?? error;

      const status = data?.status;
      if (status === 'PersonalisedStatus.added') {
        setIsPersonalised(true);
      } else if (status === 'PersonalisedStatus.removed') {
        setIsPersonalised(false);
      }
    } catch (err) {
      console.error('Failed to toggle personalised status:', err);
      errorDialog.open(
        <div style={{ textAlign: 'center' }}>
          <p>{t('error_occurred')}</p>
        </div>
      );
    } finally {
      setIsPersonalisedLoading(false);
    }
  };

  const getInitials = (text: string): string => {
    if (!text) return '?';
    return text.split(' ')
      .map(word => word.charAt(0).toUpperCase())
      .slice(0, 2)
      .join('');
  };

  return (
    <div className={styles.experienceContainer}>
      <ToastComponent />
      <div style={{ display: 'flex', alignItems: 'center', gap: '12px', marginBottom: '8px' }}>
        <h2 className={`${applyTheme(styles, 'details')}`}>
          {topicsModel.topicsIdentity}
        </h2>
        <button
          className={styles.loveButton}
          onClick={handlePersonalisedToggle}
          disabled={isPersonalisedLoading}
          aria-label={isPersonalised ? 'Remove from personalised' : 'Add to personalised'}
        >
          {isPersonalisedLoading ? (
            <span className={styles.spinner}></span>
          ) : (
            <svg width="20" height="20" viewBox="0 0 24 24" fill={isPersonalised ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="2">
              <path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z"/>
            </svg>
          )}
        </button>
        {topicsModel.quizPool?.poolsLocale && (
          <span style={{
            padding: '4px 8px',
            borderRadius: '6px',
            fontSize: '12px',
            fontWeight: 600,
            backgroundColor: theme === 'light' ? '#e3f2fd' : '#1e3a5f',
            color: theme === 'light' ? '#1976d2' : '#64b5f6'
          }}>
            {topicsModel.quizPool.poolsLocale.toUpperCase()}
          </span>
        )}
      </div>
      {topicsModel.quizPool?.poolsLocale && (<div className={styles.codeContainer} onClick={() => codeBottomController.open()}>
        <div className={styles.codeIcon}>
          <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor">
            <path d="M9.4 16.6L4.8 12l4.6-4.6L8 6l-6 6 6 6 1.4-1.4zm5.2 0l4.6-4.6-4.6-4.6L16 6l6 6-6 6-1.4-1.4z"/>
          </svg>
        </div>
        <span className={styles.codeText}>
          {topicsModel.quizPool?.poolsCode || t('error_occurred')}
        </span>
      </div>)}

      <div className={`${applyTheme(styles, 'performanceItem')}`}>

        <h2 className={`${applyTheme(styles, 'itemTitle')}`}>
          {t('topic_creator')}
        </h2>
        {/* Creator Info */}
        <div className={styles.creatorInfo}>
          <div className={styles.creatorImageContainer}>
            {topicsModel.userImageUrl && !userImageError ? (
              <Image
                src={topicsModel.userImageUrl}
                alt={topicsModel.fullNameText}
                width={34}
                height={34}
                className={styles.creatorImage}
                onError={() => setUserImageError(true)}
              />
            ) : (
              <div className={styles.creatorInitials}>
                {getInitials(topicsModel.fullNameText || topicsModel.usernameText)}
              </div>
            )}
          </div>

          <div className={styles.creatorDetails}>
            <span className={`${applyTheme(styles, 'creatorName')}`}>
              {topicsModel.usernameText}
            </span>
          </div>

          {topicsModel.creatorId && userData?.usersId !== topicsModel.creatorId && (
            <button
              className={styles.followButton}
              onClick={handleFollowToggle}
              disabled={isFollowLoading}
            >
              {isFollowLoading ? <span className={styles.spinner}></span> : (isFollowed ? t('unfollow_text') : t('follow_text'))}
            </button>
          )}
        </div>
      </div>


      {/* QR Code Bottom Sheet */}
      {topicsModel.quizPool?.poolsCode && <BottomViewer
        historyRoute="quiz-details-code"
        id={codeBottomViewerId}
        isOpen={codeBottomIsOpen}
        onClose={codeBottomController.close}
        cancelButton={{
          position: "right",
          onClick: codeBottomController.close,
          view: <DialogCancel />
        }}
        layoutProp={{
          backgroundColor: theme === 'light' ? "#fff" : "#121212",
          handleColor: "#888",
          handleWidth: "48px",
        }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        <div className={`${applyTheme(styles, 'dialogContainer')}`}>
          <h3 className={`${applyTheme(styles, 'dialogTitle')}`}>
            {t('scan_quiz_code')}
          </h3>

          {/* QR Code Display */}
          <div className={styles.qrContainer}>
            <QRCodeSVG
              value={topicsModel.quizPool?.poolsCode}
              size={200}
              level="H"
              includeMargin
              fgColor={theme === 'light' ? '#000000' : '#ffffff'}
              bgColor={theme === 'light' ? '#ffffff' : '#121212'}
            />
          </div>

          {/* Code with Copy Functionality */}
          <div
            className={styles.codeCopyContainer}
            onClick={handleCopyCode}
            role="button"
            tabIndex={0}
          >
            <div className={styles.codeCopyIcon}>
              <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor">
                <path d="M9.4 16.6L4.8 12l4.6-4.6L8 6l-6 6 6 6 1.4-1.4zm5.2 0l4.6-4.6-4.6-4.6L16 6l6 6-6 6-1.4-1.4z"/>
              </svg>
            </div>
            <span className={styles.codeCopyText}>
              {topicsModel.quizPool?.poolsCode}
            </span>
            <div className={styles.copyContainer}>
              <div className={styles.copyIcon}>
                <svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor">
                  <path d="M16 1H4c-1.1 0-2 .9-2 2v14h2V3h12V1zm3 4H8c-1.1 0-2 .9-2 2v14c0 1.1.9 2 2 2h11c1.1 0 2-.9 2-2V7c0-1.1-.9-2-2-2zm0 16H8V7h11v14z" />
                </svg>
              </div>
            </div>
          </div>
        </div>
      </BottomViewer>}

      <errorDialog.DialogViewer
        historyRoute="quiz-details-error"
        title={t('error_text')}
        buttons={[
          {
            text: t('ok_text'),
            variant: 'primary',
            onClick: () => errorDialog.close()
          }
        ]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{
          backgroundColor: theme === 'light' ? '#fff' : '#121212',
          margin: '16px 16px',
          titleColor: theme === 'light' ? '#1a1a1a' : '#fff'
        }}
      />

    </div>
  );
}