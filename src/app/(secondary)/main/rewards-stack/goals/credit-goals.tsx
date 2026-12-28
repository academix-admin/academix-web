'use client';

import { useCallback, useEffect, useState } from 'react';
import { usePageLifecycle, useNav } from '@academix-admin/navigation-stack';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { FlagIcon, TrophyIcon } from '@/components/Icons/Icons';
import { useLanguage } from '@/context/LanguageContext';
import { useTopViewer } from '@/lib/TopViewer';
import { rewardClaimed } from '@/lib/stacks/effects';
import { useOpen } from '@/lib/stacks/open-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { copyToClipboard } from '@/utils/clipboard';
import MilestoneCard from '../shared/milestone-card';
import styles from './goals.module.css';

type Kind = 'mission' | 'achievements';
type Row = { id: string; title: string; line: string; image: string | null; pays: number; need: number; have: number; rewarded: boolean; code: string | null; until: string | null };
type Raw = Record<string, any>;
const SCOPE = 'secondary_flow';
const read = (kind: Kind, x: Raw): Row => {
  const p = x[`${kind}_progress_details`] ?? {}, code = p.redeem_code_details ?? {};
  return { id: x[`${kind}_id`], title: x[`${kind}_title`] ?? '', line: x[`${kind}_description`] ?? '', image: x[`${kind}_image`] ?? null, pays: Number(x.reward_details?.reward_value) || 0, need: Number(x[`${kind}_requirement`]?.count) || 1, have: Number(p[`${kind}_progress_count`]) || 0, rewarded: p[`${kind}_progress_rewarded`] === true, code: code.redeem_code_value ?? null, until: code.redeem_code_expires ?? null };
};

/** The ones that pay play credit, for games with an entry. While those games are shut, only what a person already won shows. */
export default function CreditGoals({ kind }: { kind: Kind }) {
  const { t, lang } = useLanguage(), nav = useNav(), { games } = useOpen(), { userData } = useUserData(), me = userData?.usersId, key = `credit-goals:${kind}:${me ?? ''}:${lang}`;
  const [rows, demand, set] = useDemandState<Row[] | null>(null, { key, scope: SCOPE, persist: true, deps: [key] });
  const { showToast, ToastComponent } = useTopViewer(), [busy, setBusy] = useState('');
  const load = useCallback(() => {
    if (!me) return;
    void demand(async ({ set: put }) => {
      const { data, error } = kind === 'mission'
        ? await supabaseBrowser.rpc('fetch_user_missions', { p_locale: lang, p_limit_by: 50, p_mission_tab: 'MissionTab.all', p_after_missions: {} })
        : await supabaseBrowser.rpc('fetch_user_achievements', { p_locale: lang, p_limit_by: 50, p_achievement_tab: 'AchievementTab.all', p_after_achievements: {} });
      if (!error && Array.isArray(data)) put(data.map((x) => read(kind, x)));
    });
  }, [demand, kind, lang, me]);
  useEffect(load, [load]);
  usePageLifecycle(nav, { onResume: () => { StateStack.core.resetDemand(SCOPE, key); load(); } }, [key, load]);

  const claim = async (r: Row) => {
    if (busy) return;
    setBusy(r.id);
    const { data, error } = kind === 'mission' ? await supabaseBrowser.rpc('claim_user_mission', { p_locale: lang, p_mission_id: r.id }) : await supabaseBrowser.rpc('claim_user_achievements', { p_locale: lang, p_achievements_id: r.id });
    setBusy('');
    const said = String(data?.status ?? '').split('.')[1];
    if (!error && said === 'success') {
      const code = data.reward_claim_details?.reward_claim_redeem_code ?? {};
      set((rows ?? []).map((x) => (x.id === r.id ? { ...x, rewarded: true, code: code.redeem_code_value ?? null, until: code.redeem_code_expires ?? null } : x)));
      rewardClaimed();
    } else showToast(t(said === 'pot_empty' ? 'rw_refilling' : 'error_occurred'), 'error');
  };
  const list = (rows ?? []).filter((r) => games || r.have >= r.need).sort((a, b) => Number(a.rewarded) - Number(b.rewarded) || Number(b.have >= b.need) - Number(a.have >= a.need) || a.need - b.need);
  if (list.length === 0) return null;
  return (
    <section className={styles.section} aria-labelledby={`credit-${kind}`}>
      <ToastComponent />
      <div className={styles.top}><h2 id={`credit-${kind}`}>{t('gl_credit')}</h2></div>
      <div className={styles.credit}>
        {list.map((r) => {
          const ends = r.until ? new Date(r.until) : null, over = ends !== null && ends.getTime() < Date.now();
          return <MilestoneCard key={r.id} id={r.id} title={r.title} description={r.line} image={r.image} icon={kind === 'mission' ? <FlagIcon /> : <TrophyIcon />} rewardText={r.pays.toLocaleString(lang)} progressCount={r.have} progressRequired={r.need} rewarded={r.rewarded} redeemCode={r.code} isExpired={over}
            expiryText={ends && !over ? ends.toLocaleString(lang, { month: 'short', day: 'numeric', hour: 'numeric', minute: 'numeric' }) : null} collecting={busy === r.id} onCollect={() => void claim(r)}
            onCopy={(code) => void copyToClipboard(code).then(() => showToast(t('code_copied'), 'success'), () => showToast(t('copy_failed'), 'error'))} />;
        })}
      </div>
    </section>
  );
}
