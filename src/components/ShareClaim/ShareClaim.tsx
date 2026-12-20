'use client';

import { useEffect, useRef } from 'react';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { shareDevice, shareService } from '@/lib/share/share-service';

/**
 * Carries a guest's quiz scores onto the account that has just signed in (share loop S3). A guest's
 * device keeps a claim ticket from when they finished a shared quiz; once an account is loaded, the
 * ticket is handed in (share_claim) and dropped, used or not. Draws nothing but a short notice.
 */
export default function ShareClaim() {
  const { userData } = useUserData();
  const toast = useToast();
  const { t } = useLanguage();
  const tried = useRef(false);

  useEffect(() => {
    if (!userData || tried.current) return;
    const ticket = shareDevice.ticket();
    if (!ticket) return;
    tried.current = true;
    (async () => {
      const r = await shareService.claim(ticket);
      if (r.ok) {
        shareDevice.clearTicket();
        if (r.data.moved > 0) toast.show({ id: 'share-claimed', tone: 'success', message: t('share_claimed', { n: r.data.moved }) });
      } else if (r.error === 'share_claim_invalid') {
        shareDevice.clearTicket();
      } else {
        tried.current = false; // a network problem: try again on the next visit
      }
    })();
  }, [userData, toast, t]);

  return null;
}
