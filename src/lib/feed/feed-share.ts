import { quizUrl } from '@/lib/share/share-service';
import { withRef } from '@/lib/share/share-link';

/** Send a quiz to someone: the phone's own share sheet, or its link copied. The link plays without an account. Null: they changed their mind. */
export async function sendQuiz({ code, words, username }: { code: string; words: string; username?: string | null }): Promise<'sent' | 'copied' | null> {
  const url = withRef(quizUrl(code), username);
  try {
    if (navigator.share) { await navigator.share({ text: words, url }); return 'sent'; }
    await navigator.clipboard.writeText(`${words} ${url}`);
    return 'copied';
  } catch { return null; }
}
