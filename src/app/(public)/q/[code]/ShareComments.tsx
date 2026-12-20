'use client';

import { useState } from 'react';
import Link from 'next/link';
import { TextInput } from '@academix-admin/forms';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { shareService, type ShareComment, type ShareComments as Comments } from '@/lib/share/share-service';
import type { Loaded } from '@/lib/stacks/share-stack';
import styles from './SharePlay.module.css';

const ERRORS: Record<string, string> = {
  share_comment_links: 'share_comment_err_links',
  share_comment_slow: 'share_comment_err_slow',
  share_comment_invalid: 'share_comment_err_invalid',
  share_sign_up_required: 'share_err_sign_up',
};

/** "3 min ago", in the reader's language. */
function ago(iso: string, lang: string): string {
  const s = Math.round((new Date(iso).getTime() - Date.now()) / 1000);
  const rtf = new Intl.RelativeTimeFormat(lang, { numeric: 'auto' });
  // Within 45 s either way is "now": the server's clock can run a little ahead of this device's.
  if (s > -45) return rtf.format(0, 'second');
  if (Math.abs(s) < 60) return rtf.format(s, 'second');
  if (Math.abs(s) < 3600) return rtf.format(Math.round(s / 60), 'minute');
  if (Math.abs(s) < 86400) return rtf.format(Math.round(s / 3600), 'hour');
  return rtf.format(Math.round(s / 86400), 'day');
}

/**
 * Comments under a shared quiz (share loop S4). Anyone reads; posting needs an account (a guest is
 * asked to sign up). ONE box to write in (store-manager's rule). Report on others' comments; Hide on
 * your own, or on any comment when it is your quiz. New comments arrive live (the quiz's channel).
 */
export default function ShareComments({
  code, comments, onChanged, onMore,
}: {
  code: string;
  comments: Loaded<Comments>;
  onChanged: () => void;
  onMore: () => void;
}) {
  const { t, lang } = useLanguage();
  const toast = useToast();
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const data = comments.data;
  const rows = data?.rows ?? [];

  const post = async () => {
    const body = text.trim();
    if (!body || busy) return;
    setBusy(true);
    setError(null);
    const r = await shareService.postComment(code, body);
    setBusy(false);
    if (!r.ok) { setError(ERRORS[r.error] ?? 'share_err_generic'); return; }
    setText('');
    onChanged();
  };

  const report = async (c: ShareComment) => {
    const r = await shareService.reportComment(c.id);
    if (r.ok) toast.show({ id: 'share-reported', tone: 'success', message: t('share_comment_reported') });
    onChanged();
  };

  const hide = async (c: ShareComment) => {
    await shareService.hideComment(c.id);
    onChanged();
  };

  return (
    <section className={styles.comments} aria-labelledby="share-comments">
      <h2 id="share-comments" className={styles.boardTitle}>{t('share_comments_title')}</h2>

      {data?.can_post ? (
        <form className={styles.commentBox} onSubmit={(e) => { e.preventDefault(); void post(); }}>
          <TextInput
            id="share-comment"
            name="share-comment"
            label={t('share_comment_label')}
            hint={t('share_comment_hint')}
            value={text}
            onChange={(v) => { setText(v); setError(null); }}
            maxLength={280}
            inputProps={{ enterKeyHint: 'send' }}
            suffix={
              <button type="submit" className={authStyles.fieldAction} disabled={!text.trim() || busy}>{t('share_comment_post')}</button>
            }
            classNames={{ ...authFieldClasses('default'), label: styles.srOnly }}
          />
        </form>
      ) : data ? (
        <p className={styles.small}>
          <Link className={authStyles.linkButton} href="/signup">{t('share_comment_sign_up')}</Link>
        </p>
      ) : null}
      {error && <p className={styles.error} role="alert">{t(error)}</p>}

      {rows.length === 0 ? (
        <p className={styles.muted}>{comments.loading && !data ? t('share_loading') : t('share_comments_empty')}</p>
      ) : (
        <ul className={styles.commentList}>
          {rows.map((c) => (
            <li key={c.id} className={styles.comment}>
              <CommentAvatar name={c.name} image={c.image} />
              <div className={styles.commentMain}>
                <p className={styles.commentHead}>
                  <span className={styles.commentName}>@{c.name.replace(/^@/, '')}</span>
                  {c.by_maker && <span className={styles.makerTag}>{t('share_comment_maker')}</span>}
                  <span className={styles.commentTime}>{ago(c.created_at, lang)}</span>
                </p>
                <p className={styles.commentBody}>{c.body}</p>
                <div className={styles.commentTools}>
                  {data?.can_post && !c.mine && (
                    <button type="button" className={styles.toolButton} onClick={() => report(c)}>{t('share_comment_report')}</button>
                  )}
                  {(c.mine || data?.is_maker) && (
                    <button type="button" className={styles.toolButton} onClick={() => hide(c)}>{t('share_comment_hide')}</button>
                  )}
                </div>
              </div>
            </li>
          ))}
        </ul>
      )}
      {data?.more && (
        <button type="button" className={authStyles.linkButton} onClick={onMore}>{t('share_comments_more')}</button>
      )}
    </section>
  );
}

function CommentAvatar({ name, image }: { name: string; image: string | null }) {
  const initials = name.replace(/^@/, '').slice(0, 2).toUpperCase() || '?';
  return image ? (
    // eslint-disable-next-line @next/next/no-img-element -- profile pictures come from storage and Google; next/image would need every host listed
    <img className={styles.avatar} src={image} alt="" width={32} height={32} />
  ) : (
    <span className={styles.avatar} style={{ width: 32, height: 32 }} aria-hidden="true">{initials}</span>
  );
}
