import { useEffect } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { Avatar } from '@academix-admin/avatar';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useToast } from '@academix-admin/toast';
import { QRCodeSVG } from 'qrcode.react';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useHost } from '@/lib/stacks/host-stack';
import { short } from '@/lib/feed/feed-rules';
import { inviteUrl } from '@/lib/share/share-link';
import { copyToClipboard } from '@/utils/clipboard';
import { roleName } from '@/utils/roleLadder';
import { useWaitedTooLong } from '@/hooks/use-component-state';
import { dialogLayout } from '@/styles/dialog-layout';
import FeedScene from '@/components/FeedScene/FeedScene';
import Seal, { type SealKind } from '@/components/Seal/Seal';
import { ChevronRightIcon, QrCodeIcon } from '@/components/Icons/Icons';
import styles from './profile-page.module.css';

/** Who you are, as others meet you: picture, seal, role and what you have made, with Edit profile and the code a friend scans to join. */
export default function ProfileCard({ onSeal }: { onSeal: (seal: SealKind) => void }) {
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const toast = useToast();
  const code = useDialog();
  const { host } = useHost(userData?.usersId || undefined, lang);
  const late = useWaitedTooLong(!userData);
  const h = host && host !== 'failed' ? host : null;
  const seal = h?.seal;
  useEffect(() => onSeal(seal), [seal, onSeal]);

  if (!userData) {
    return (
      <article className={styles.card}>
        <div className={styles.picture} aria-hidden="true"><FeedScene scene="world" still /></div>
        {late
          ? <p className={styles.failed}>{t('pf_failed')} <button type="button" className={styles.glass} onClick={() => window.location.reload()}>{t('try_again')}</button></p>
          : <div className={styles.wait} role="status" aria-label={t('loading')} />}
      </article>
    );
  }

  const url = inviteUrl(userData.usersUsername), role = userData.usersRole;
  const share = async () => {
    try {
      if (navigator.share) await navigator.share({ text: t('fr_share_text'), url });
      else { await copyToClipboard(url); toast.show({ id: 'pf-copied', tone: 'success', message: t('share_copied') }); }
    } catch { /* dismissed */ }
  };
  const openCode = () => code.open(
    <div className={styles.code}>
      <div className={styles.codeBox}><QRCodeSVG value={url} size={216} title={t('pf_code')} /></div>
      <b>{userData.usersUsername}</b>
      <p>{t('pf_code_body')}</p>
    </div>,
  );
  const figures = h && (h.followers || h.approved_questions || h.plays)
    ? [[h.followers, 'pf_followers'], [h.approved_questions, 'pf_questions'], [h.plays, 'pf_plays']] as const : null;

  return (
    <article className={styles.card}>
      <div className={styles.picture} aria-hidden="true"><FeedScene scene="world" live still /></div>
      <div className={styles.who}>
        <span className={styles.face}><Avatar src={userData.usersImage} name={userData.usersNames} size={76} alt="" /></span>
        <div className={styles.words}>
          <h2>{userData.usersNames} <Seal kind={seal} size={22} /></h2>
          <span>{userData.usersUsername}</span>
        </div>
      </div>
      {role && (
        <button type="button" className={styles.role} onClick={() => void nav.push('roles_page')}>
          <b>{roleName(role.rolesType, t, lang)}</b><span>{t('pf_tier', { n: role.rolesLevel || 1 })}</span><ChevronRightIcon size={20} />
        </button>
      )}
      {figures && (
        <button type="button" className={styles.figures} onClick={() => void nav.push('host_page', { hostId: userData.usersId })} aria-label={t('pf_my_page')}>
          {figures.map(([n, label]) => <span key={label}><b>{short(n, lang)}</b>{t(label)}</span>)}
          <ChevronRightIcon size={20} />
        </button>
      )}
      <div className={styles.acts}>
        <button type="button" className={styles.edit} onClick={() => void nav.push('edit_profile')}>{t('edit_profile')}</button>
        <button type="button" className={styles.glass} onClick={openCode}><QrCodeIcon size={22} />{t('pf_code')}</button>
      </div>
      <code.DialogViewer
        historyRoute="profile-code"
        title={t('pf_code')}
        showCancel={false}
        buttons={[{ text: t('close_text'), variant: 'secondary', onClick: code.close }, { text: t('fr_share'), variant: 'primary', onClick: () => void share() }]}
        layoutProp={{ ...dialogLayout, margin: '16px' }}
      />
    </article>
  );
}
