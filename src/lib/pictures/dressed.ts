import type { FeedAnswer, FeedCard, FeedQuiz } from '@/lib/feed/feed-rules';
import { quizBeat, quizLook } from './looks';

/** A quiz as it arrives from the server, wearing its own picture and beat. `answers`: what could be given away. */
export const dressed = <Q extends Pick<FeedQuiz, 'id' | 'title' | 'scene' | 'beat'>>(q: Q, answers: string[] = []): Q => ({ ...q, scene: quizLook(q, answers), beat: quizBeat(q) });
export const dressedCard = (c: FeedCard): FeedCard => dressed(c, c.question.options.map((o) => o.body));
export const dressedOpen = <Q extends FeedQuiz>(q: Q, answers: FeedAnswer[]): Q => dressed(q, answers.map((a) => a.words));
