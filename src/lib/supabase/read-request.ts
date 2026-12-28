/**
 * Reads give up after 20 seconds, as the app's do. state-stack runs one read of a key at a time, so while a
 * read hangs, Try again joins it and does nothing. Only reads: a write is never cut short, because the
 * server may still finish it and the person would do it twice.
 */
export const READ_TIMEOUT_MS = 20_000;

const READ_RPC = /\/rest\/v1\/rpc\/(get_|fetch_|has_|host_page|integrity_my_hold|integrity_holds|play_credit_summary|notification_list|notification_unread|gift_mine|hunt_list|ad_dashboard|practice_available|practice_stats|quiz_review|first_game_offer|tell_us_mine|tell_desk|help_me|help_agents)/;

export function isReadRequest(input: RequestInfo | URL, init?: RequestInit): boolean {
  const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
  if (!url.includes('/rest/v1/')) return false;
  return url.includes('/rpc/') ? READ_RPC.test(url) : (init?.method ?? 'GET') === 'GET';
}
