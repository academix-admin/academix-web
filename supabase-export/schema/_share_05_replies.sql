-- Share loop S4b (21 Dec 2026): replies under a shared quiz's comments, the way social apps thread them.
-- Prepared, NOT applied: needs the owner's OK.
--
-- One level of threads, like Instagram and TikTok: a reply hangs under a top-level comment. Replying
-- to a reply files it under the same top-level comment and names the person answered ("@ada"), so a
-- thread never drifts right off a phone screen. The list shows top-level comments with their reply
-- count; "View 3 replies" loads the thread oldest first.
--
-- Same moderation as comments (_share_04): the same length/link/rate rules (replies count toward the
-- 5 a minute / 60 a day), Report and Hide work on a reply as on a comment, and hiding a top-level
-- comment takes its thread out of view with it (kept, not deleted).
-- A reply is broadcast on `share:<code>` (event `comment`, payload carries `parent`), so open pages
-- update without polling.
--
-- share_post_comment gains p_parent (DEFAULT NULL): the old two-argument function is dropped so the
-- call stays unambiguous; existing callers (named p_code, p_body) keep working unchanged.
-- Errors: as _share_04, plus share_reply_invalid (parent missing, hidden or on another quiz).
-- Rollback: _share_05_replies.rollback.sql.

-- ---------------------------------------------------------------- CHECK (read only)
SELECT to_regclass('public.share_comment_table') IS NOT NULL AS has_s4,
       NOT EXISTS (SELECT 1 FROM information_schema.columns
                    WHERE table_schema = 'public' AND table_name = 'share_comment_table'
                      AND column_name = 'share_comment_parent') AS column_free;

-- ---------------------------------------------------------------- APPLY
BEGIN;

ALTER TABLE public.share_comment_table
  ADD COLUMN share_comment_parent   uuid REFERENCES public.share_comment_table (share_comment_id) ON DELETE CASCADE,
  ADD COLUMN share_comment_reply_to uuid REFERENCES public.users_table (users_id) ON DELETE SET NULL;
CREATE INDEX share_comment_parent_idx ON public.share_comment_table (share_comment_parent, share_comment_created, share_comment_id)
  WHERE share_comment_parent IS NOT NULL;

-- Top-level comments, newest first, a page at a time, each with its visible reply count.
CREATE OR REPLACE FUNCTION public.share_comments(p_code text, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_limit int := greatest(1, least(coalesce(p_limit, 30), 50));
  v_rows jsonb;
  v_more boolean;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  WITH page AS (
    SELECT c.*, u.users_username, u.users_image,
           (SELECT count(*) FROM public.share_comment_table r
             WHERE r.share_comment_parent = c.share_comment_id AND r.share_comment_hidden IS NULL) AS replies
      FROM public.share_comment_table c
      JOIN public.users_table u ON u.users_id = c.share_comment_author
     WHERE c.share_quiz_id = v_quiz.share_quiz_id
       AND c.share_comment_parent IS NULL
       AND c.share_comment_hidden IS NULL
       AND (p_before IS NULL OR (c.share_comment_created, c.share_comment_id) < (p_before, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
     ORDER BY c.share_comment_created DESC, c.share_comment_id DESC
     LIMIT v_limit + 1
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', share_comment_id,
           'name', users_username,
           'image', users_image,
           'body', share_comment_body,
           'created_at', share_comment_created,
           'mine', share_comment_author = v_uid,
           'by_maker', share_comment_author = v_quiz.share_quiz_owner,
           'replies', replies)
           ORDER BY share_comment_created DESC, share_comment_id DESC) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM (SELECT page.*, row_number() OVER (ORDER BY share_comment_created DESC, share_comment_id DESC) AS rn FROM page) p;

  RETURN jsonb_build_object(
    'rows', v_rows,
    'more', coalesce(v_more, false),
    'can_post', v_uid IS NOT NULL AND NOT public.is_guest()
                AND EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid),
    'is_maker', v_uid IS NOT NULL AND v_uid = v_quiz.share_quiz_owner);
END;
$function$;

-- A comment's replies, oldest first (a thread reads top to bottom), a page at a time after a cursor.
CREATE OR REPLACE FUNCTION public.share_comment_replies(p_comment_id uuid, p_after timestamp with time zone DEFAULT NULL::timestamp with time zone, p_after_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_limit int := greatest(1, least(coalesce(p_limit, 20), 50));
  v_rows jsonb;
  v_more boolean;
BEGIN
  SELECT q.share_quiz_owner INTO v_owner
    FROM public.share_comment_table c
    JOIN public.share_quiz_table q ON q.share_quiz_id = c.share_quiz_id
   WHERE c.share_comment_id = p_comment_id
     AND c.share_comment_parent IS NULL
     AND c.share_comment_hidden IS NULL
     AND q.share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  WITH page AS (
    SELECT r.*, u.users_username, u.users_image, t.users_username AS reply_to_name
      FROM public.share_comment_table r
      JOIN public.users_table u ON u.users_id = r.share_comment_author
      LEFT JOIN public.users_table t ON t.users_id = r.share_comment_reply_to
     WHERE r.share_comment_parent = p_comment_id
       AND r.share_comment_hidden IS NULL
       AND (p_after IS NULL OR (r.share_comment_created, r.share_comment_id) > (p_after, coalesce(p_after_id, '00000000-0000-0000-0000-000000000000'::uuid)))
     ORDER BY r.share_comment_created, r.share_comment_id
     LIMIT v_limit + 1
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', share_comment_id,
           'parent', share_comment_parent,
           'name', users_username,
           'image', users_image,
           'body', share_comment_body,
           'reply_to', reply_to_name,
           'created_at', share_comment_created,
           'mine', share_comment_author = v_uid,
           'by_maker', share_comment_author = v_owner)
           ORDER BY share_comment_created, share_comment_id) FILTER (WHERE rn <= v_limit), '[]'::jsonb),
         count(*) > v_limit
    INTO v_rows, v_more
    FROM (SELECT page.*, row_number() OVER (ORDER BY share_comment_created, share_comment_id) AS rn FROM page) p;

  RETURN jsonb_build_object('rows', v_rows, 'more', coalesce(v_more, false));
END;
$function$;

DROP FUNCTION public.share_post_comment(text, text);
CREATE FUNCTION public.share_post_comment(p_code text, p_body text, p_parent uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := public._share_account();
  v_quiz public.share_quiz_table;
  v_body text := regexp_replace(btrim(coalesce(p_body, '')), '\s+', ' ', 'g');
  v_parent public.share_comment_table;
  v_root uuid;
  v_reply_to uuid;
  v_id uuid;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  IF char_length(v_body) NOT BETWEEN 1 AND 280 THEN
    RAISE EXCEPTION 'share_comment_invalid';
  END IF;
  IF v_body ~* '(https?://|www\.|\.(com|ng|net|org|io|co|xyz|link|ly)(/|\s|$))' THEN
    RAISE EXCEPTION 'share_comment_links';
  END IF;
  IF (SELECT count(*) FROM public.share_comment_table
       WHERE share_comment_author = v_uid AND share_comment_created > now() - interval '1 minute') >= 5
     OR (SELECT count(*) FROM public.share_comment_table
          WHERE share_comment_author = v_uid AND share_comment_created > now() - interval '1 day') >= 60 THEN
    RAISE EXCEPTION 'share_comment_slow';
  END IF;

  -- A reply: the comment answered must be on this quiz and in view. Threads are one level deep, so a
  -- reply to a reply joins the same thread and names the person answered.
  IF p_parent IS NOT NULL THEN
    SELECT * INTO v_parent FROM public.share_comment_table
     WHERE share_comment_id = p_parent AND share_quiz_id = v_quiz.share_quiz_id AND share_comment_hidden IS NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'share_reply_invalid';
    END IF;
    v_root := coalesce(v_parent.share_comment_parent, v_parent.share_comment_id);
    IF v_parent.share_comment_parent IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.share_comment_table
                        WHERE share_comment_id = v_root AND share_comment_hidden IS NULL) THEN
      RAISE EXCEPTION 'share_reply_invalid';
    END IF;
    v_reply_to := CASE WHEN v_parent.share_comment_parent IS NOT NULL AND v_parent.share_comment_author <> v_uid
                       THEN v_parent.share_comment_author END;
  END IF;

  INSERT INTO public.share_comment_table (share_quiz_id, share_comment_author, share_comment_body, share_comment_parent, share_comment_reply_to)
  VALUES (v_quiz.share_quiz_id, v_uid, v_body, v_root, v_reply_to)
  RETURNING share_comment_id INTO v_id;

  BEGIN
    PERFORM realtime.send(jsonb_build_object('code', v_quiz.share_quiz_code, 'parent', v_root), 'comment', 'share:' || v_quiz.share_quiz_code, false);
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN jsonb_build_object('id', v_id, 'parent', v_root);
END;
$function$;

REVOKE ALL ON FUNCTION public.share_comment_replies(uuid, timestamptz, uuid, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.share_post_comment(text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_comment_replies(uuid, timestamptz, uuid, integer) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.share_post_comment(text, text, uuid) TO authenticated, service_role;

COMMIT;
