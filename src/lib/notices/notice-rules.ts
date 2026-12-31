import { momentWords } from '@/utils/moment-words';

/**
 * What a notification says and where it goes (ACADEMIX_PLAN Part X, row 4; _launch_02). The server sends a kind
 * and its facts, never a sentence; the words are here. The app's notice_rules.dart is the same list.
 * A kind this version does not know is left out, so the server can add one before the apps do.
 */
export type Notice = { id: string; kind: string; at: string; read: boolean; facts: Record<string, unknown> };
export type NoticePage = { items: Notice[]; next: { at: string; id: string } | null };
export type NoticeIcon = 'cup' | 'game' | 'back' | 'in' | 'out' | 'warn' | 'credit' | 'person' | 'clock' | 'seal' | 'shield' | 'message';
export type NoticeView = {
  title: string; titleArgs: Record<string, string>;
  body: string | null; bodyArgs: Record<string, string>;
  icon: NoticeIcon;
  /** The page it opens, pushed onto the stack the person is in; 'friends' is a section of the Reward tab, 'quiz' the Quiz tab; null: nothing to open. */
  to: { page: string; params: Record<string, string> } | 'friends' | 'quiz' | null;
};

const text = (v: unknown) => (v === null || v === undefined ? '' : String(v));

export function noticeView(n: Notice, lang: string): NoticeView | null {
  const f = n.facts ?? {};
  const topic = text(f.topic);
  const coins = (v: unknown) => new Intl.NumberFormat(lang, { maximumFractionDigits: 2 }).format(Number(v ?? 0) || 0);
  const view = (title: string, icon: NoticeIcon, to: NoticeView['to'], titleArgs = {}, body: string | null = null, bodyArgs = {}): NoticeView =>
    ({ title, titleArgs, body, bodyArgs, icon, to });
  switch (n.kind) {
    case 'game_result': {
      const to = { page: 'quiz_result_page', params: { poolsId: text(f.pools_id) } };
      return Number(f.won ?? 0) > 0
        ? view('nt_won', 'cup', to, { amount: coins(f.won) }, Number(f.rank ?? 0) > 0 ? 'nt_won_body' : 'nt_topic', { topic, rank: text(f.rank) })
        : view('nt_result', 'game', to, {}, Number(f.rank ?? 0) > 0 ? 'nt_result_body' : 'nt_topic', { topic, rank: text(f.rank) });
    }
    case 'game_cancelled': {
      const why = f.why === 'nobody' ? 'nt_nobody' : 'nt_cancelled';   // _quiz_09: played, but nobody picked an answer
      return view(why, 'back', { page: 'quiz_challenge', params: { topicsId: text(f.topics_id), pType: 'public' } }, {}, `${why}_body`, { topic });
    }
    case 'top_up':
    case 'withdraw': {
      const to = { page: 'view_transaction', params: { transactionId: text(f.transaction_id) } };
      const key = n.kind === 'top_up' ? 'nt_top_up' : 'nt_withdraw';
      return f.ok ? view(key, n.kind === 'top_up' ? 'in' : 'out', to, { amount: coins(f.amount) }) : view(`${key}_failed`, 'warn', to, { amount: coins(f.amount) }, `${key}_failed_body`);
    }
    case 'play_credit':
      return view('nt_credit', 'credit', { page: 'play_credit', params: {} }, { amount: coins(f.amount) }, f.source === 'REPORT' ? 'nt_credit_report' : 'nt_credit_invite');
    case 'friend_request':
      return view('nt_friend_request', 'person', 'friends', { name: text(f.name) });
    case 'friend_accepted':
      return view('nt_friend_accepted', 'person', 'friends', { name: text(f.name) });
    case 'friend_joined':
      return view('nt_friend_joined', 'person', 'friends', { name: text(f.name) }, 'nt_friend_joined_body');
    case 'pin_reset':
      return view('nt_pin_reset', 'warn', { page: 'security_page', params: {} }, {}, 'nt_pin_reset_body', { when: momentWords(f.until, lang) });
    case 'password_changed':
    case 'pin_changed':
      return view(`nt_${n.kind}`, 'warn', { page: 'security_page', params: {} }, {}, `nt_${n.kind}_body`);
    case 'verified':
      return view('nt_verified', 'seal', { page: 'get_verified', params: {} }, {}, 'nt_verified_body');
    case 'verify_no':
      return view('nt_verify_no', 'warn', { page: 'get_verified', params: {} }, {}, `vf_no_${['link', 'name', 'number'].includes(text(f.reason)) ? text(f.reason) : 'other'}`);
    case 'seal_off':
      return view('nt_seal_off', 'warn', { page: 'get_verified', params: {} }, {}, f.why === 'name' ? 'vf_ended_name' : 'vf_ended_examiner');
    case 'quiz_checked':
      return view('nt_quiz_checked', 'shield', { page: 'feed_play', params: { quizId: text(f.quiz) } }, { title: text(f.title) }, 'nt_quiz_checked_body');
    case 'quiz_not_checked':
      return view('nt_quiz_not_checked', 'warn', { page: 'feed_play', params: { quizId: text(f.quiz) } }, { title: text(f.title) }, 'nt_quiz_not_checked_body');
    case 'team_answer':
      return view('nt_answer', 'message', { page: 'help_talk', params: { id: text(f.tell) } }, {}, 'nt_answer_body');
    case 'desk_waiting':
      return view('nt_desk', 'message', { page: 'help_desk', params: {} }, {}, 'nt_desk_body');
    case 'money_watch':   // administrators only; the list is in management
      return view('nt_watch', 'warn', null, {}, 'nt_watch_body');
    case 'games_open':
      return view('nt_games_open', 'cup', 'quiz', {}, 'nt_games_open_body');
    case 'grow':     // the growth desk's messages (_grow_01_desk); one this version does not know is left out
      if (f.play === 'share_again') return view('nt_share_again', 'person', { page: 'share_maker', params: {} }, { n: text(f.n), title: text(f.title) }, 'nt_share_again_body');
      if (f.play === 'make_one') return view('nt_make_one', 'game', { page: 'share_maker', params: {} }, {}, 'nt_make_one_body');
      if (f.play === 'how_is_it') return view('nt_how_is_it', 'message', { page: 'help_write', params: {} }, {}, 'nt_how_is_it_body');
      return null;
    case 'tonight':
      return view(f.joined ? 'nt_tonight_in' : 'nt_tonight', 'clock', null, {}, 'nt_topic', { topic });
    default:
      return null;
  }
}

/** The list under day headings, newest first: today, yesterday, then the date. */
export function noticeDays(items: Notice[], lang: string, words: { today: string; yesterday: string }, now = new Date()): { day: string; items: Notice[] }[] {
  const start = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const out: { day: string; items: Notice[] }[] = [];
  for (const n of items) {
    const at = new Date(n.at);
    const ago = Math.round((start(now) - start(at)) / 86_400_000);
    const day = ago <= 0 ? words.today : ago === 1 ? words.yesterday
      : at.toLocaleDateString(lang, { day: 'numeric', month: 'long', ...(at.getFullYear() === now.getFullYear() ? {} : { year: 'numeric' }) });
    const last = out[out.length - 1];
    if (last?.day === day) last.items.push(n); else out.push({ day, items: [n] });
  }
  return out;
}
