import { useDemandState } from '@academix-admin/state-stack';

/** The way to play and entry a player last joined, per topic (5.4d): the next visit arrives ready. */
export type QuizLastChoice = Record<string, { gameModeId: string; challengeId: string }>;

export const useQuizLastChoice = () =>
  useDemandState<QuizLastChoice>({}, { key: 'quiz-last-choice', scope: 'secondary_flow' });
