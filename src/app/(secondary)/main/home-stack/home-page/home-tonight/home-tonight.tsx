'use client';

import { useCallback, useEffect, useState } from 'react';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { BackendUserDisplayQuizTopicModel, UserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import { PaginateModel } from '@/models/paginate-model';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import styles from './home-tonight.module.css';
import SponsoredCard from '@/components/SponsoredCard/SponsoredCard';

/**
 * The daily 8pm game (launch gate 7, _games_01; owner 24 Dec 2026: daily 8pm, MINI, a different topic each day).
 * Shows nothing until a game is scheduled (the switch is off until launch). Join opens the game like the Quiz tab
 * does: the open-games page is read, the open pool of tonight's game the server names (sealing can make many; a normal
 * game of the same topic runs beside them and is not one) is handed over, and quiz_commitment takes it from there (pay, PIN, waiting room until 8pm).
 */

type Game = {
  status: 'Games.ok'; starts_at: string; topics_id: string; challenge_id: string; pools_id: string | null; open_pools_id: string | null; topic: string;
  price: number; min_players: number; questions: number; started: boolean; players: number; games: number; joined: boolean;
};
type Loaded = Game | { status: 'Games.none' } | null;
const KEY = 'home-tonight';

function useNow(ms: number) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => { const id = setInterval(() => setNow(Date.now()), ms); return () => clearInterval(id); }, [ms]);
  return now;
}

export default function HomeTonight() {
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const [state, demand] = useDemandState<Loaded>(null, { key: KEY, scope: 'secondary_flow', deps: [lang] });
  const [opening, setOpening] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  const now = useNow(30000);

  const load = useCallback(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('get_scheduled_game', { p_locale: lang });
      set(error || !data ? { status: 'Games.none' } : (data as Loaded));
    });
  }, [demand, lang]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', KEY); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);

  const game = state && state.status === 'Games.ok' ? (state as Game) : null;
  if (!game || game.started) return null;

  const start = new Date(game.starts_at);
  const left = Math.max(0, start.getTime() - now);
  const h = Math.floor(left / 3600000), m = Math.floor((left % 3600000) / 60000);
  const today = new Date(now).toDateString() === start.toDateString();
  const time = start.toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' });

  const join = async () => {
    if (opening) return;
    setOpening(true); setNote(null);
    try {
      const { data, error } = await supabaseBrowser.rpc('fetch_public_quizzes', {
        p_locale: lang, p_limit_by: 200, p_type: 'public', p_after_quiz_topics: new PaginateModel().toJson(),
      });
      if (error) throw error;
      const quizzes = ((data || []) as BackendUserDisplayQuizTopicModel[]).map((r) => new UserDisplayQuizTopicModel(r));
      // Only a pool of tonight's game: a normal game of the same topic runs beside it (_games_02) and is not this one.
      const pick = game.open_pools_id ? quizzes.find((q) => q.quizPool?.poolsId === game.open_pools_id) : undefined;
      if (!pick?.quizPool?.poolsId) {
        // Every pool of the game is full right now: the Quiz tab opens a new one for the same 8pm start.
        setNote(t('tn_full'));
        void nav.goToGroupId('quiz-stack');
        return;
      }
      nav.provideObject('getQuizByPoolsId', () => (id: string) => quizzes.find((q) => q.quizPool?.poolsId === id), { global: true, scope: 'quiz-topics' });
      await nav.push('quiz_commitment', { poolsId: pick.quizPool.poolsId, action: 'public' });
    } catch (err) {
      console.error('[HomeTonight] join failed:', err);
      setNote(t('tn_failed'));
    } finally {
      setOpening(false);
    }
  };

  return (
    <section className={styles.card} aria-label={t('tn_label')}>
      <div className={styles.head}>
        <span className={styles.when}>{t(today ? 'tn_today' : 'tn_tomorrow', { time })}</span>
        <span className={styles.left} role="timer">{left > 0 ? t('tn_starts_in', { h: String(h), m: String(m) }) : t('tn_starting')}</span>
      </div>
      <h2 className={styles.topic}>{game.topic}</h2>
      <p className={styles.facts}>
        <span><CurrencySymbol size={14} /> {game.price.toLocaleString(lang)}</span>
        <span>{t('tn_questions', { n: String(game.questions) })}</span>
        <span>{t('tn_players', { n: game.players.toLocaleString(lang), min: String(game.min_players) })}</span>
      </p>
      {game.joined
        ? <p className={styles.joined}>{t('tn_joined')}</p>
        : <button type="button" className={styles.join} onClick={join} disabled={opening} aria-busy={opening}>{t('tn_join')}</button>}
      {note && <p className={styles.note} role="status">{note}</p>}
      <p className={styles.small}>{t('tn_rule', { min: String(game.min_players) })}</p>
      <SponsoredCard placement="tonight_sponsor" variant="line" />
    </section>
  );
}
