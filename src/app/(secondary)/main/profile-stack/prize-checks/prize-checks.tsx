'use client';

import { useCallback, useEffect, useState } from 'react';
import { Scaffold, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useDialog } from '@academix-admin/dialog-viewer';
import { Avatar } from '@academix-admin/avatar';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { dialogLayout } from '@/styles/dialog-layout';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import styles from './prize-checks.module.css';

/**
 * Prize checks (ACADEMIX_PLAN 5.4f measures 5-6, owner 22 Dec 2026): paid-game prizes held because the
 * answers' signals scored under 60 on 2+ questions. Administrators only (the server checks). Release
 * pays it (one person); void needs two different administrators. Nobody deciding in 72 hours pays it.
 */

type Person = { users_names?: string; users_username?: string; users_image?: string | null } | null;
type Pairing = { games: number; a_wins: number; b_wins: number; found_on: string; a: Person; b: Person };
type Hold = {
  prize_hold_id: string; amount: number; score: number; void_votes: number; you_voted: boolean;
  created_at: string; release_at: string; topic: string | null;
  evidence: { questions?: number; left_app?: number; copy_paste?: number; fast?: number; blur?: number; shared_device?: boolean };
  player: { users_names?: string; users_username?: string; users_image?: string | null } | null;
};

export default function PrizeChecks() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  nav.title(t('pc_title'));
  const confirm = useDialog();
  const [holds, setHolds] = useState<Hold[] | null>(null);
  const [pairings, setPairings] = useState<Pairing[]>([]);
  const [state, setState] = useState<'loading' | 'ready' | 'denied' | 'error'>('loading');
  const [busy, setBusy] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);

  const load = useCallback(async () => {
    const { data, error } = await supabaseBrowser.rpc('integrity_holds', { p_locale: lang });
    if (error) { setState('error'); return; }
    if (data?.status === 'Hold.not_allowed') { setState('denied'); return; }
    setHolds((data?.holds ?? []) as Hold[]);
    setPairings((data?.pairings ?? []) as Pairing[]);
    setState('ready');
  }, [lang]);

  useEffect(() => { if (userData) void load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) void load(); } }, [userData, load]);

  const decide = async (h: Hold, decision: 'release' | 'void') => {
    confirm.close();
    setBusy(h.prize_hold_id);
    setMessage(null);
    const { data, error } = await supabaseBrowser.rpc('integrity_decide', { p_locale: lang, p_hold_id: h.prize_hold_id, p_decision: decision, p_note: null });
    setBusy(null);
    const s = error ? 'error' : String(data?.status ?? '');
    setMessage(t(`pc_result_${s.replace('Hold.', '') || 'error'}`));
    void load();
  };

  const [pending, setPending] = useState<{ h: Hold; decision: 'release' | 'void' } | null>(null);
  const ask = (h: Hold, decision: 'release' | 'void') => {
    setPending({ h, decision });
    confirm.open(
      <p className={styles.confirmText}>
        {decision === 'release'
          ? t('pc_confirm_release', { coins: Math.round(h.amount).toLocaleString(lang), who: h.player?.users_username ?? '' })
          : h.void_votes >= 1 ? t('pc_confirm_void_final') : t('pc_confirm_void_first')}
      </p>,
    );
  };

  const signs = (e: Hold['evidence']) => [
    e.left_app ? t(e.left_app === 1 ? 'pc_sign_left_one' : 'pc_sign_left', { n: String(e.left_app) }) : null,
    e.copy_paste ? t(e.copy_paste === 1 ? 'pc_sign_copy_one' : 'pc_sign_copy', { n: String(e.copy_paste) }) : null,
    e.fast ? t(e.fast === 1 ? 'pc_sign_fast_one' : 'pc_sign_fast', { n: String(e.fast) }) : null,
    e.blur ? t(e.blur === 1 ? 'pc_sign_blur_one' : 'pc_sign_blur', { n: String(e.blur) }) : null,
    e.shared_device ? t('pc_sign_device') : null,
  ].filter(Boolean) as string[];

  return (
    <Scaffold appBar={<Header title={t('pc_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        <p className={styles.lead}>{t('pc_lead')}</p>
        {message && <p className={styles.message} role="status">{message}</p>}
        {state === 'loading' && <div className={styles.skeleton} aria-hidden="true" />}
        {state === 'denied' && <p className={styles.state}>{t('pc_denied')}</p>}
        {state === 'error' && <p className={styles.state}>{t('cf_load_failed')}</p>}
        {state === 'ready' && holds && holds.length === 0 && <p className={styles.state}>{t('pc_empty')}</p>}
        {state === 'ready' && holds && holds.length > 0 && (
          <ul className={styles.list}>
            {holds.map((h) => (
              <li key={h.prize_hold_id} className={styles.card}>
                <div className={styles.top}>
                  <Avatar src={h.player?.users_image} name={h.player?.users_names || h.player?.users_username} size={44} alt="" />
                  <div className={styles.who}>
                    <span className={styles.name}>{h.player?.users_username || h.player?.users_names}</span>
                    <span className={styles.sub}>{h.topic}</span>
                  </div>
                  <span className={styles.amount}><CurrencySymbol size={14} /> {Math.round(h.amount).toLocaleString(lang)}</span>
                </div>
                <div className={styles.score}>
                  <span className={styles.scoreValue}>{h.score}</span>
                  <span className={styles.scoreWords}>{t('pc_score', { n: String(h.evidence.questions ?? 0) })}</span>
                </div>
                <ul className={styles.signs}>{signs(h.evidence).map((s) => <li key={s}>{s}</li>)}</ul>
                <p className={styles.sub}>{t('pc_auto', { date: new Date(h.release_at).toLocaleString(lang, { weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }) })}</p>
                <div className={styles.actions}>
                  <button type="button" className={styles.release} disabled={busy === h.prize_hold_id} onClick={() => ask(h, 'release')}>{t('pc_release')}</button>
                  <button type="button" className={styles.void} disabled={busy === h.prize_hold_id || h.you_voted} onClick={() => ask(h, 'void')}>
                    {h.you_voted ? t('pc_voted') : t('pc_void_votes', { n: String(h.void_votes) })}
                  </button>
                </div>
              </li>
            ))}
          </ul>
        )}
        {state === 'ready' && pairings.length > 0 && (
          <section className={styles.pairings} aria-labelledby="pc-pairings">
            <h2 id="pc-pairings" className={styles.h2}>{t('pc_pairings_title')}</h2>
            <p className={styles.sub}>{t('pc_pairings_lead')}</p>
            <ul className={styles.list}>
              {pairings.map((pr, i) => (
                <li key={i} className={styles.pair}>
                  <Avatar src={pr.a?.users_image} name={pr.a?.users_names || pr.a?.users_username} size={36} alt="" />
                  <Avatar src={pr.b?.users_image} name={pr.b?.users_names || pr.b?.users_username} size={36} alt="" />
                  <span className={styles.who}>
                    <span className={styles.name}>{pr.a?.users_username} · {pr.b?.users_username}</span>
                    <span className={styles.sub}>{t('pc_pairing_line', { games: String(pr.games), a: String(pr.a_wins), b: String(pr.b_wins) })}</span>
                  </span>
                </li>
              ))}
            </ul>
          </section>
        )}
      </div>
      <confirm.DialogViewer
        historyRoute="prize-check-confirm"
        title={t('pc_confirm_title')}
        buttons={[
          { text: t('cancel_text'), variant: 'secondary', onClick: () => confirm.close() },
          pending?.decision === 'void'
            ? { text: t('pc_void'), variant: 'danger', onClick: () => { if (pending) void decide(pending.h, 'void'); } }
            : { text: t('pc_release'), variant: 'primary', onClick: () => { if (pending) void decide(pending.h, 'release'); } },
        ]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </Scaffold>
  );
}
