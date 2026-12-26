'use client';

import { Avatar as PersonAvatar } from '@academix-admin/avatar';
import { useEffect, useRef, useState } from 'react';
import { flushSync } from 'react-dom';
import Link from 'next/link';
import { TextInput } from '@academix-admin/forms';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { shareService, type ShareComment, type ShareComments as Comments } from '@/lib/share/share-service';
import { useShareReplies, type Loaded } from '@/lib/stacks/share-stack';
import styles from './SharePlay.module.css';
import { quizCommented } from '@/lib/stacks/effects';

const ERRORS: Record<string, string> = {
  share_comment_links: 'share_comment_err_links',
  share_comment_slow: 'share_comment_err_slow',
  share_comment_invalid: 'share_comment_err_invalid',
  share_reply_invalid: 'share_comment_err_reply',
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

const handle = (name: string) => `@${name.replace(/^@/, '')}`;

/** Who is being answered: the comment replied to, and the thread (top-level comment) it files under. */
type ReplyTarget = { id: string; root: string; name: string };

/**
 * Comments under a shared quiz (share loop S4), threaded like social apps (S4b, _share_05): replies
 * hang one level under a top-level comment, and a reply to a reply joins the same thread naming the
 * person answered, so a thread never runs off a phone screen. Anyone reads; posting needs an account
 * (a guest is asked to sign up). ONE box to write in (store-manager's rule): Reply points that box at
 * a comment. Report on others' comments and replies; Hide on your own, or on any when it is your quiz.
 * New comments and replies arrive live (the quiz's channel); an open thread re-reads when its count
 * changes.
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
  // On the page the moment it is sent; the server's copy replaces it when the list comes back.
  const [sending, setSending] = useState<{ body: string; root: string | null } | null>(null);
  const [gone, setGone] = useState<Set<string>>(new Set());
  const [error, setError] = useState<string | null>(null);
  const [replyTo, setReplyTo] = useState<ReplyTarget | null>(null);
  const [open, setOpen] = useState<Set<string>>(new Set());
  const boxRef = useRef<HTMLFormElement>(null);
  const data = comments.data;
  const rows = (data?.rows ?? []).filter((c) => !gone.has(c.id));
  // Threads exist once the server sends reply counts (_share_05 applied); until then, flat comments.
  const threaded = rows.some((c) => typeof c.replies === 'number');

  const toggle = (id: string, show?: boolean) =>
    setOpen((prev) => {
      const next = new Set(prev);
      if (show ?? !next.has(id)) next.add(id); else next.delete(id);
      return next;
    });

  // Reply moves the one box under the thread being answered (social apps answer in place, not at the
  // top of the list). The move is committed inside the tap so the field can be focused in it and a
  // phone raises its keyboard.
  const startReply = (target: ReplyTarget) => {
    flushSync(() => {
      setReplyTo(target);
      setError(null);
    });
    document.getElementById('share-comment')?.focus({ preventScroll: true });
    boxRef.current?.scrollIntoView({ block: 'center', behavior: 'smooth' });
  };

  const post = async () => {
    const body = text.trim();
    if (!body || sending) return;
    const target = replyTo;
    setError(null);
    setText('');
    setReplyTo(null);
    if (target) toggle(target.root, true);
    setSending({ body, root: target?.root ?? null });
    const r = await shareService.postComment(code, body, target?.id ?? null);
    if (r.ok) { quizCommented(code); onChanged(); return; }
    // Not sent: their words go back in the box, where they were writing.
    setSending(null);
    setText(body);
    setReplyTo(target);
    setError(ERRORS[r.error] ?? 'share_err_generic');
  };
  useEffect(() => { setSending(null); }, [data]);

  const report = async (c: ShareComment) => {
    toast.show({ id: 'share-reported', tone: 'success', message: t('share_comment_reported') });
    if (!(await shareService.reportComment(c.id)).ok) toast.show({ id: 'share-reported', tone: 'error', message: t('fd_not_saved') });
    onChanged();
  };

  const hide = async (c: ShareComment) => {
    setGone((s) => new Set(s).add(c.id));
    const r = await shareService.hideComment(c.id);
    if (!r.ok) { setGone((s) => { const n = new Set(s); n.delete(c.id); return n; }); toast.show({ id: 'share-hidden', tone: 'error', message: t('fd_not_saved') }); }
    onChanged();
  };

  const box = (
    <form ref={boxRef} className={replyTo ? `${styles.commentBox} ${styles.replyBox}` : styles.commentBox} onSubmit={(e) => { e.preventDefault(); void post(); }}>
      {replyTo && (
        <p className={styles.replyingTo}>
          <span>{t('share_replying_to', { name: replyTo.name.replace(/^@/, '') })}</span>
          <button type="button" className={styles.toolButton} onClick={() => setReplyTo(null)}>{t('share_reply_cancel')}</button>
        </p>
      )}
      <TextInput
        id="share-comment"
        name="share-comment"
        label={t(replyTo ? 'share_reply_label' : 'share_comment_label')}
        hint={t(replyTo ? 'share_reply_label' : 'share_comment_hint')}
        value={text}
        onChange={(v) => { setText(v); setError(null); }}
        maxLength={280}
        inputProps={{ enterKeyHint: 'send' }}
        suffix={
          <button type="submit" className={authStyles.fieldAction} disabled={!text.trim() || sending !== null}>{t('share_comment_post')}</button>
        }
        classNames={{ ...authFieldClasses('default'), label: styles.srOnly }}
      />
      {error && <p className={`${styles.error} ${styles.boxError}`} role="alert">{t(error)}</p>}
    </form>
  );

  const tools = { canPost: Boolean(data?.can_post), isMaker: Boolean(data?.is_maker), threaded, report, hide, reply: startReply, lang };

  return (
    <section className={styles.comments} aria-labelledby="share-comments">
      <h2 id="share-comments" className={styles.boardTitle}>{t('share_comments_title')}</h2>

      {data?.can_post ? (
        !replyTo && box
      ) : data ? (
        <p className={styles.small}>
          <Link className={authStyles.linkButton} href="/signup">{t('share_comment_sign_up')}</Link>
        </p>
      ) : null}

      {sending && !sending.root && <Sending body={sending.body} />}
      {rows.length === 0 ? (
        !sending && <p className={styles.muted}>{comments.loading && !data ? t('share_loading') : t('share_comments_empty')}</p>
      ) : (
        <ul className={styles.commentList}>
          {rows.map((c) => (
            <li key={c.id} className={styles.commentItem}>
              <CommentRow c={c} root={c.id} {...tools} />
              {threaded && (c.replies ?? 0) > 0 && (
                <Thread
                  comment={c}
                  open={open.has(c.id)}
                  onToggle={() => toggle(c.id)}
                  tools={tools}
                />
              )}
              {sending?.root === c.id && <Sending body={sending.body} small />}
              {replyTo?.root === c.id && box}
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

/** Your words, on their way. */
function Sending({ body, small }: { body: string; small?: boolean }) {
  const { t } = useLanguage();
  return (
    <div className={small ? `${styles.comment} ${styles.reply}` : styles.comment} style={{ opacity: 0.6 }} role="status">
      <div className={styles.commentMain}><p className={styles.commentHead}><span className={styles.commentTime}>{t('share_comment_sending')}</span></p><p className={styles.commentBody}>{body}</p></div>
    </div>
  );
}

type Tools = {
  canPost: boolean;
  isMaker: boolean;
  threaded: boolean;
  lang: string;
  report: (c: ShareComment) => void;
  hide: (c: ShareComment) => void;
  reply: (target: ReplyTarget) => void;
};

/** One comment or reply: avatar, name, time, the words, then Reply / Report / Hide. */
function CommentRow({ c, root, small, canPost, isMaker, threaded, lang, report, hide, reply }: { c: ShareComment; root: string; small?: boolean } & Tools) {
  const { t } = useLanguage();
  return (
    <div className={small ? `${styles.comment} ${styles.reply}` : styles.comment}>
      <CommentAvatar name={c.name} image={c.image} size={small ? 24 : 32} />
      <div className={styles.commentMain}>
        <p className={styles.commentHead}>
          <span className={styles.commentName}>{handle(c.name)}</span>
          {c.by_maker && <span className={styles.makerTag}>{t('share_comment_maker')}</span>}
          <span className={styles.commentTime}>{ago(c.created_at, lang)}</span>
        </p>
        <p className={styles.commentBody}>
          {c.reply_to && <span className={styles.mention}>{handle(c.reply_to)} </span>}
          {c.body}
        </p>
        <div className={styles.commentTools}>
          {canPost && threaded && (
            <button type="button" className={styles.toolButton} onClick={() => reply({ id: c.id, root, name: c.name })}>{t('share_comment_reply')}</button>
          )}
          {canPost && !c.mine && (
            <button type="button" className={styles.toolButton} onClick={() => report(c)}>{t('share_comment_report')}</button>
          )}
          {(c.mine || isMaker) && (
            <button type="button" className={styles.toolButton} onClick={() => hide(c)}>{t('share_comment_hide')}</button>
          )}
        </div>
      </div>
    </div>
  );
}

/** A top-level comment's replies: "View 3 replies" opens them, oldest first; re-read when the count moves. */
function Thread({ comment, open, onToggle, tools }: { comment: ShareComment; open: boolean; onToggle: () => void; tools: Tools }) {
  const { t } = useLanguage();
  const count = comment.replies ?? 0;
  const { replies, reload, loadMore } = useShareReplies(comment.id, open);
  const seen = useRef(count);
  useEffect(() => {
    if (open && seen.current !== count) reload();
    seen.current = count;
  }, [open, count, reload]);
  const rows = replies.data?.rows ?? [];

  return (
    <div className={styles.thread}>
      {open && rows.length > 0 && (
        <ul className={styles.replyList}>
          {rows.map((r) => (
            <li key={r.id}><CommentRow c={r} root={comment.id} small {...tools} /></li>
          ))}
        </ul>
      )}
      {open && replies.loading && rows.length === 0 && <p className={styles.threadNote}>{t('share_loading')}</p>}
      <div className={styles.threadTools}>
        {open && replies.data?.more && (
          <button type="button" className={styles.threadButton} onClick={loadMore}>{t('share_replies_more')}</button>
        )}
        <button type="button" className={styles.threadButton} aria-expanded={open} onClick={onToggle}>
          <i aria-hidden="true" />
          {open ? t('share_replies_hide') : count === 1 ? t('share_replies_view_one') : t('share_replies_view', { n: count })}
        </button>
      </div>
    </div>
  );
}

function CommentAvatar({ name, image, size = 32 }: { name: string; image: string | null; size?: number }) {
  return <PersonAvatar src={image} name={name} size={size} alt="" />;
}
