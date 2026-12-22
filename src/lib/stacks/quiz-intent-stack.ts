import { useAtom } from '@academix-admin/state-stack';

/**
 * "Play this topic again" from the end of a quiz (5.4d): the quiz page sits outside the main stack,
 * so it leaves the topic here and the Quiz tab opens Choose how to play for it (arriving ready with
 * the last way and entry), then clears it.
 */
export const usePlayAgainIntent = () => useAtom<string | null>('quiz-play-again', null);

/** "Join with a code" from Home (5.4g): the Quiz tab opens its code sheet, once. */
export const useJoinCodeIntent = () => useAtom<boolean>('quiz-join-code', false);
