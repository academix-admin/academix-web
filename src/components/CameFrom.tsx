'use client';

import { useEffect } from 'react';
import { FROM_KEY, keepFrom, slugIn, type CameFrom as Kept } from '@/lib/grow/came-from';

/** Counts the link someone came by, once, and tells it whose first day it was. Draws nothing; people who came by no link cost nothing. */
export default function CameFrom() {
  useEffect(() => {
    let off: (() => void) | undefined, gone = false;
    let kept: Kept | null = null;
    const save = () => { try { localStorage.setItem(FROM_KEY, JSON.stringify(kept)); } catch { /* storage off */ } };
    try { kept = keepFrom(localStorage.getItem(FROM_KEY), slugIn(location.search), Date.now()); } catch { return; }
    if (!kept) return;
    const k = kept;
    save();
    void import('@/lib/supabase/client').then(async ({ supabaseBrowser }) => {
      if (gone) return;
      if (!k.opened) { const { error } = await supabaseBrowser.rpc('grow_open', { p_slug: k.slug }); if (!error) { k.opened = true; save(); } }
      if (gone) return;
      const { data } = supabaseBrowser.auth.onAuthStateChange((_, session) => {
        const id = session?.user.id;
        if (!id || k.told.includes(id)) return;
        k.told = [...k.told, id].slice(-4);
        // Never inside the sign-in's own call: it holds the lock the next request waits for.
        setTimeout(() => void supabaseBrowser.rpc('grow_came', { p_slug: k.slug }).then(({ error }) => { if (error) k.told = k.told.filter((x) => x !== id); else save(); }), 0);
      });
      off = () => data.subscription.unsubscribe();
    }).catch(() => { /* a count, never a reason to stop a page */ });
    return () => { gone = true; off?.(); };
  }, []);
  return null;
}
