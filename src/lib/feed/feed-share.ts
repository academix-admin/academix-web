import { quizUrl } from '@/lib/share/share-service';
import { withRef } from '@/lib/share/share-link';
import { withQuestion, withScore, type Score } from '@/lib/share/score';

/** Send a quiz to someone: the phone's own share sheet, or its link copied. The link plays without an account, `score` makes its preview a dare, and `question` opens it on the one they were looking at. Null: they changed their mind. */
export async function sendQuiz({ code, words, username, score, question }: { code: string; words: string; username?: string | null; score?: Score | null; question?: string | null }): Promise<'sent' | 'copied' | null> {
  const url = withRef(withQuestion(withScore(quizUrl(code), score), question), username);
  try {
    if (navigator.share) { await navigator.share({ text: words, url }); return 'sent'; }
    await navigator.clipboard.writeText(`${words} ${url}`);
    return 'copied';
  } catch { return null; }
}
