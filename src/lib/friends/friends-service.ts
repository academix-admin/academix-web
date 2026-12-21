import { supabaseBrowser } from '@/lib/supabase/client';

/**
 * Friends, two-way (_friends_01). A friendship is seen by both people: made when someone signs up with
 * an inviter, or when one asks and the other accepts. The server reads who you are from the session;
 * nothing here sends a user id of yours.
 */
export type FriendTab = 'friends' | 'requests' | 'suggested';

export type Friend = {
  users_id: string;
  names: string;
  username: string;
  image: string | null;
  /** active: friends; pending: a request; none: not connected (a suggestion). */
  status: 'active' | 'pending' | 'none';
  /** A request waiting on you (false: one you sent). */
  incoming: boolean;
  since: string | null;
  source: 'referral' | 'request' | null;
  invited_by_me: boolean;
  invited_me: boolean;
  /** Where their invite stands, when you invited them (Referral.active / completed / failed / none). */
  invite_status: string | null;
  /** The cursor: when they became friends, asked, or last played. */
  at: string;
  /** _invite_01, for a friend you invited: what their paid games have earned you, and their first steps. */
  earned?: number | null;
  first_quiz?: boolean;
  first_deposit?: boolean;
};

export type FriendCounts = {
  friends: number; requests: number; invited: number;
  /** _invite_01: earnings from friends' games (withdrawable), this month and in all; play credit from invites. */
  earned_total?: number; earned_month?: number; credit_total?: number;
};
export type FriendPage = { rows: Friend[]; more: boolean; counts: FriendCounts };
export type FriendOutcome<T> = { ok: true; data: T } | { ok: false; error: string };

async function call<T>(fn: string, args: Record<string, unknown>): Promise<FriendOutcome<T>> {
  const { data, error } = await supabaseBrowser.rpc(fn, args);
  if (error) return { ok: false, error: error.message };
  return { ok: true, data: data as T };
}

export const friendsService = {
  list: (tab: FriendTab, after?: { at: string; id: string } | null, search?: string | null) =>
    call<FriendPage>('friends_list', {
      p_tab: tab,
      p_before: after?.at ?? null,
      p_before_id: after?.id ?? null,
      p_search: search || null,
      p_limit: 20,
    }),
  request: (userId: string) => call<{ status: string }>('friend_request', { p_user: userId }),
  respond: (userId: string, accept: boolean) => call<{ status: string }>('friend_respond', { p_user: userId, p_accept: accept }),
  remove: (userId: string) => call<{ status: string }>('friend_remove', { p_user: userId }),
};

/** Server error codes to words (keys in i18n). */
export function friendErrorKey(error: string): string {
  if (error.includes('friends_slow')) return 'fr_err_slow';
  if (error.includes('friends_not_found')) return 'fr_err_gone';
  if (error.includes('friends_sign_up_required')) return 'fr_err_sign_up';
  return 'error_occurred';
}
