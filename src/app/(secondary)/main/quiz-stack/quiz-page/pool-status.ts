type Translate = (key: string, vars?: Record<string, string>) => string;

/** Seconds as people read a countdown: "1h 5m", "2m 10s", "45s". */
export function countdown(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const hours = Math.floor(s / 3600);
  const minutes = Math.floor((s % 3600) / 60);
  const secs = s % 60;
  return hours > 0 ? `${hours}h ${minutes}m` : minutes > 0 ? (secs ? `${minutes}m ${secs}s` : `${minutes}m`) : `${secs}s`;
}

/**
 * A pool's state in words, with the time left when there is one (5.4c): "Waiting for players · 1m 20s
 * left", "Starting in 12s", "In play · 4m left", "Cancelled", "Open to join". The app's oqStatus matches.
 */
export function poolStatusWords(t: Translate, status: string | null | undefined, seconds: number): string {
  if (status === 'PoolJob.cancelled') return t('oq_cancelled');
  if (!status) return t('oq_open');
  // The countdown has run out but the server has not moved the pool on yet: say what happens now.
  if (seconds <= 0) {
    if (status === 'PoolJob.start_pool') return t('oq_started');
    if (status === 'PoolJob.pool_period') return t('oq_play_over');
    if (status === 'PoolJob.pool_ended') return t('oq_play_over');
    return t('oq_getting_ready');
  }
  const time = countdown(seconds);
  switch (status) {
    case 'PoolJob.waiting': return t('oq_waiting', { time });
    case 'PoolJob.extended_waiting': return t('oq_extended', { time });
    case 'PoolJob.pool_period': return t('oq_in_play', { time });
    case 'PoolJob.start_pool': return t('oq_starting', { time });
    default: return t('oq_open');
  }
}

/**
 * True once `endAt` has come. A countdown shows whole seconds, so its last tick ("0s") can land a few
 * milliseconds early; within the final second counts as reached, or Play would stay off at "0s".
 */
export function reached(endAt: string | null | undefined): boolean {
  if (!endAt) return true;
  return Date.now() >= new Date(endAt).getTime() - 999;
}

/** The game in words: "1v1 · 300 to enter · 10 questions". */
export function gameFacts(
  t: Translate,
  challenge: { gameModeModel?: { gameModeChecker?: string | null } | null; challengePrice: number; challengeQuestionCount: number } | null | undefined,
): string {
  if (!challenge) return '';
  return [
    challenge.gameModeModel?.gameModeChecker === 'GameMode.1v1' ? t('qz_mode_1v1') : t('qz_mode_group'),
    challenge.challengePrice > 0 ? t('qz_entry', { amount: challenge.challengePrice.toLocaleString() }) : t('qz_free'),
    challenge.challengeQuestionCount > 0 ? t('qz_questions', { n: String(challenge.challengeQuestionCount) }) : null,
  ].filter(Boolean).join(' · ');
}
