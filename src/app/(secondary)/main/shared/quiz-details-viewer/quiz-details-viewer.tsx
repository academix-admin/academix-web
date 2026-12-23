'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from './quiz-details-viewer.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { UserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import { useBottomController } from "@academix-admin/bottom-viewer";
import QuizShareSheet from '../../quiz-stack/quiz-page/quiz-share-sheet/quiz-share-sheet';
import Image from 'next/image';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from '@/lib/stacks/user-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useNav } from '@academix-admin/navigation-stack';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';
import { dialogLayout } from '@/styles/dialog-layout';

interface QuizDetailsViewerProps {
  topicsModel: UserDisplayQuizTopicModel;
}

export default function QuizDetailsViewer({ topicsModel }: QuizDetailsViewerProps) {
  const { theme, applyTheme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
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
      errorDialog.open();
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
      errorDialog.open();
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

  const isMe = !topicsModel.creatorId || userData?.usersId === topicsModel.creatorId;
  const maker = topicsModel.usernameText && topicsModel.usernameText !== 'unknown' ? topicsModel.usernameText : null;
  const code = topicsModel.quizPool?.poolsCode;

  // 5.4c (22 Dec): the topic as one header: its tile, its name, who made it with Follow, and Save
  // (keep it in Just for you). A pool's code opens the shared share sheet. It was a heading, a
  // grey "TOPIC CREATOR" box and a custom QR sheet; the old one is in _unused/academix-web/quiz-challenge-v1.
  return (
    <section className={styles.topic}>
      <ToastComponent />
      <div className={styles.head}>
        <span className={styles.tile} aria-hidden="true">
          {topicsModel.topicsImageUrl ? (
            <Image src={topicsModel.topicsImageUrl} alt="" width={56} height={56} className={styles.tileImg} />
          ) : getInitials(topicsModel.topicsIdentity)}
        </span>
        <span className={styles.words}>
          <h2 className={styles.title}>{topicsModel.topicsIdentity}</h2>
          {maker && (
            <span className={styles.by}>
              <span className={styles.avatar} aria-hidden="true">
                {topicsModel.userImageUrl && !userImageError ? (
                  <Image src={topicsModel.userImageUrl} alt="" width={20} height={20} className={styles.avatarImg} onError={() => setUserImageError(true)} />
                ) : getInitials(topicsModel.fullNameText || maker)}
              </span>
              {t('qd_by', { name: maker })}
            </span>
          )}
        </span>
        <button
          type="button"
          className={isPersonalised ? `${styles.save} ${styles.saveOn}` : styles.save}
          onClick={handlePersonalisedToggle}
          disabled={isPersonalisedLoading}
          aria-pressed={isPersonalised}
          aria-label={isPersonalised ? t('qd_saved') : t('qd_save')}
        >
          <svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true">
            <path d="M12 21s-7.5-4.6-9.5-9.1C1.1 8.6 3.3 5 6.8 5c2 0 3.4 1 4.2 2.3h2C13.8 6 15.2 5 17.2 5c3.5 0 5.7 3.6 4.3 6.9C19.5 16.4 12 21 12 21z"
              fill={isPersonalised ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="2" strokeLinejoin="round" />
          </svg>
        </button>
      </div>
      {(!isMe || code) && (
        <div className={styles.actions}>
          {!isMe && (
            <button type="button" className={isFollowed ? `${styles.chip} ${styles.chipOn}` : styles.chip}
              onClick={handleFollowToggle} disabled={isFollowLoading} aria-pressed={isFollowed}>
              {isFollowLoading ? <span className={styles.spinner} aria-label={t('loading')} /> : (isFollowed ? t('qd_following') : t('qd_follow', { name: maker ?? '' }))}
            </button>
          )}
          {/* 5.4j: the host's page (their topics and badges). */}
          {!isMe && topicsModel.creatorId && (
            <button type="button" className={styles.chip} onClick={() => nav.push('host_page', { hostId: topicsModel.creatorId })}>{t('hp_open')}</button>
          )}
          {code && (
            <button type="button" className={styles.chip} onClick={() => codeBottomController.open()} aria-label={t('oq_share_code')}>
              {code}
            </button>
          )}
        </div>
      )}

      {code && (
        <QuizShareSheet historyRoute="quiz-details-code" id={codeBottomViewerId} isOpen={codeBottomIsOpen}
          onClose={codeBottomController.close} code={code} onCopy={handleCopyCode} />
      )}

      <errorDialog.DialogViewer
        historyRoute="quiz-details-error"
        title={t('error_text')}
        message={t('error_occurred')}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: () => errorDialog.close() }]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </section>
  );
}