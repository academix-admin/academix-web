'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useIsTop, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useActiveQuiz } from '@/lib/stacks/active-quiz-stack';
import { useOpen } from '@/lib/stacks/open-stack';
import FeedScene from '@/components/FeedScene/FeedScene';
import { topicScene } from '@/lib/feed/topic-scene';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import styles from './home-tonight.module.css';
import { useReminder } from '@/lib/stacks/reminder-stack';
import { useFirstGame } from '@/lib/stacks/first-game-stack';
import { shareLink } from '@/app/(public)/practise/share';
import { useToast } from '@academix-admin/toast';
import SponsoredCard from '@/components/SponsoredCard/SponsoredCard';

/**
 * The daily 8pm game (launch gate 7, _games_01; owner 24 Dec 2026: daily 8pm, MINI, a different topic each day).
 * Shows nothing until a game is scheduled (the switch is off until launch). Join opens the pool the server
 * names, by id, in this stack (it scanned 200 open games for it); with every pool full it opens the entry
 * itself, which starts another pool for the same 8pm. Once you are in, it opens your waiting room.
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
  const open = useOpen();
  const [state, demand] = useDemandState<Loaded>(null, { key: KEY, scope: 'secondary_flow', deps: [lang] });
  const [activeQuiz] = useActiveQuiz(lang);
  const now = useNow(30000);
  const { reminder, load: loadReminder, toggle: toggleReminder, saving } = useReminder(lang);
  const toast = useToast();
  const { offer, load: loadOffer, claim, claiming } = useFirstGame(lang);

  const load = useCallback(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('get_scheduled_game', { p_locale: lang });
      set(error || !data ? { status: 'Games.none' } : (data as Loaded));
    });
  }, [demand, lang]);
  const reload = useCallback(() => { StateStack.core.resetDemand('secondary_flow', KEY); load(); }, [load]);
  useEffect(() => { if (userData) { load(); loadReminder(); loadOffer(); } }, [userData, load, loadReminder, loadOffer]);
  usePageLifecycle(nav, { onResume: () => { if (userData) reload(); } }, [userData, reload]);
  // Joining happens over this page now: read again when it is back on top.
  const isTop = useIsTop();
  const covered = useRef(false);
  useEffect(() => {
    if (!isTop) covered.current = true;
    else if (covered.current) { covered.current = false; reload(); }
  }, [isTop, reload]);

  const game = state && state.status === 'Games.ok' ? (state as Game) : null;
  if (!game || game.started || (!open.games && !game.joined)) return null;

  const start = new Date(game.starts_at);
  const left = Math.max(0, start.getTime() - now);
  const h = Math.floor(left / 3600000), m = Math.floor((left % 3600000) / 60000);
  const today = new Date(now).toDateString() === start.toDateString();
  const time = start.toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' });

  const mine = game.joined && activeQuiz?.topicsId === game.topics_id ? activeQuiz.quizPool?.poolsId : undefined;
  // A new player's first game, free or half (_launch_07): one tap takes the credit and opens the game, where it pays.
  const first = !game.joined && offer?.status === 'First.ok' ? offer : null;
  const toPay = first ? Math.max(0, game.price - first.amount) : game.price;
  const join = async () => {
    if (first) await claim();
    if (game.open_pools_id) void nav.push('quiz_commitment', { poolsId: game.open_pools_id, action: 'public' });
    else void nav.push('quiz_challenge', { topicsId: game.topics_id, pType: 'public', challengeId: game.challenge_id });
  };

  // "Join me at 8pm" (Part X, row 7): opens signed out, and carries who sent it.
  const invite = async () => {
    const how = await shareLink('/tonight', t('tn_invite_text', { topic: game.topic, time }), userData?.usersUsername);
    if (how === 'copied') toast.show({ message: t('tn_copied'), tone: 'success' });
  };

  return (
    <section className={styles.card} aria-label={t('tn_label')}>
      <FeedScene scene={topicScene(game.topic)} live={isTop} />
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
      {game.joined && <p className={styles.joined}>{t('tn_joined')}</p>}
      {mine && <button type="button" className={styles.join} onClick={() => void nav.push('quiz_commitment', { poolsId: mine, action: 'active' })}>{t('tn_open')}</button>}
      {first && <p className={styles.first}>{t(toPay === 0 ? 'fg_free' : 'fg_half', { amount: first.amount.toLocaleString(lang), days: String(first.days) })}</p>}
      {!game.joined && offer?.status === 'First.phone_needed' && <button type="button" className={styles.quiet} onClick={() => void nav.goToGroupId('profile-stack').then((p) => p.push('edit_profile'))}>{t('fg_phone')}</button>}
      {!game.joined && <button type="button" className={styles.join} disabled={claiming} onClick={() => void join()}>{first ? t(toPay === 0 ? 'fg_play_free' : 'fg_play_for', { amount: toPay.toLocaleString(lang) }) : t('tn_join')}</button>}
      <div className={styles.more}>
        {(reminder === 'off' || reminder === 'on') && <button type="button" className={styles.quiet} aria-pressed={reminder === 'on'} disabled={saving} onClick={() => void toggleReminder()}>{t(reminder === 'on' ? 'tn_reminded' : 'tn_remind')}</button>}
        <button type="button" className={styles.quiet} onClick={() => void invite()}>{t('tn_invite')}</button>
      </div>
      <p className={styles.small}>{t('tn_rule', { min: String(game.min_players) })}</p>
      <SponsoredCard placement="tonight_sponsor" variant="line" />
    </section>
  );
}
