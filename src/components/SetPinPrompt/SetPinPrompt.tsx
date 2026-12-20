'use client';

import { useEffect, useRef } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useHasLoginPin } from '@/lib/stacks/login-pin-stack';
import { dialogLayout } from '@/styles/dialog-layout';

/**
 * Asks an account with no PIN to set one (ACADEMIX_PLAN 5.4 E6, item 5). Email and phone sign-ups
 * from 28 Jul to 19 Dec 2026 were created with no PIN; without one the app lock cannot cover the
 * account and payments cannot be confirmed. Shown once per visit; "Later" leaves it until the next.
 * Setting it goes through the existing flow: a code to the email or phone, then the new PIN.
 * Rendered by the home tab's first page (navigation needs to be inside a stack).
 */
export default function SetPinPrompt() {
  const { t } = useLanguage();
  const nav = useNav();
  const { userData } = useUserData();
  const { hasPin } = useHasLoginPin(userData?.usersId);
  const prompt = useDialog();
  const shown = useRef(false);

  useEffect(() => {
    if (hasPin !== false || shown.current) return;
    shown.current = true;
    prompt.open(<p style={{ margin: 0 }}>{t('set_pin_prompt_body')}</p>);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hasPin]);

  return (
    <prompt.DialogViewer
      historyRoute="set-pin-prompt"
      title={t('set_pin_prompt_title')}
      buttons={[
        {
          text: t('set_pin_prompt_action'),
          variant: 'primary',
          onClick: async () => {
            prompt.close();
            await (await nav.goToGroupId('profile-stack')).push('security_verification', {
              request: 'Pin',
              isNew: true,
              returnGroup: 'home-stack',
            });
          },
        },
      ]}
      showCancel
      cancelText={t('later_text')}
      closeOnBackdrop={false}
      layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
    />
  );
}
