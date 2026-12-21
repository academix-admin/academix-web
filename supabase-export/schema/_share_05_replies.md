# _share_05: replies under shared-quiz comments (prepared 21 Dec 2026, not applied)

Threads one level deep, as on Instagram and TikTok. A reply to a reply joins the same thread and names
the person answered. The same moderation as comments applies (length, no links, 5 a minute / 60 a day,
Report, Hide).

- New columns `share_comment_parent`, `share_comment_reply_to`.
- `share_comments` returns top-level comments only, each with `replies`.
- New `share_comment_replies(p_comment_id, p_after, p_after_id, p_limit)`, oldest first.
- `share_post_comment(p_code, p_body, p_parent DEFAULT NULL)` replaces the two-argument version.
  Existing named calls keep working.

Web and app already ship the UI. It shows threads only once `replies` arrives, so before this is
applied, both show flat comments as today.

**Order.** Run the CHECK at the top of `_share_05_replies.sql`. Then `_share_05_replies.test.sql` must
fail with `DRYRUN_OK ...`, then apply, then refresh the mirror (share_comments, share_post_comment,
share_comment_replies). Rollback: `_share_05_replies.rollback.sql`. It hides replies (kept) before
dropping the columns.
