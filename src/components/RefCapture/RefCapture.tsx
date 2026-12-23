'use client';

import { useEffect } from 'react';
import { useShareInvite } from '@/lib/stacks/share-stack';

/**
 * Growth (owner, 23 Dec 2026: "every 100 people bring at least 2... starting from me and my team"). Any shared
 * link carries who sent it (`?ref=<username>`, or the older `?invite=`). On any public page this remembers it
 * for a day, so sign-up's "Who invited you?" starts with that person (removable), and the invite rewards go
 * to them when the friend plays. Draws nothing. A choice already made (removed) is kept.
 */
export default function RefCapture() {
  const { invite, setInvite } = useShareInvite();
  useEffect(() => {
    const q = new URLSearchParams(window.location.search);
    const u = (q.get('ref') ?? q.get('invite'))?.replace(/^@/, '').trim();
    if (!u || !/^[a-z0-9._]{3,30}$/i.test(u)) return;
    if (invite && (invite.dismissed || invite.username.toLowerCase() === u.toLowerCase())) return;
    setInvite({ username: u, names: '', title: '', dismissed: false });
  }, [invite, setInvite]);
  return null;
}
