'use client';

import { useRouter } from 'next/navigation';
import { useLanguage } from '@/context/LanguageContext';
import { authStyles } from '@/components/AuthShell/AuthShell';
import { useSocialSignOutModel } from './useSocialSignOutModel';

/**
 * The last line of every Google sign-up step (2 to 7): which Google account is signing up, and a way
 * to sign out of it and stop. Draws nothing for an email sign-up, which has no session yet.
 */
export default function SocialSignOut({ disabled = false }: { disabled?: boolean }) {
  const { t } = useLanguage();
  const router = useRouter();
  const model = useSocialSignOutModel();
  if (!model.social) return null;

  const signOut = async () => {
    if (await model.signOut()) router.replace('/welcome');
  };

  return (
    <p className={authStyles.footer}>
      {model.email ? t('signup_social_as', { email: model.email }) : null}
      <button
        type="button"
        className={authStyles.linkButton}
        onClick={signOut}
        disabled={disabled || model.busy}
      >
        {t('signup_social_sign_out')}
      </button>
    </p>
  );
}
