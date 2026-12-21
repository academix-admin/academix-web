-- _share_05 ROLLBACK: back to _share_04 (flat comments). Replies are hidden first (kept, not
-- deleted), so they do not reappear as top-level comments once the thread column is gone.
BEGIN;
UPDATE public.share_comment_table
   SET share_comment_hidden = coalesce(share_comment_hidden, now()),
       share_comment_hidden_by = coalesce(share_comment_hidden_by, 'author')
 WHERE share_comment_parent IS NOT NULL;
DROP FUNCTION IF EXISTS public.share_comment_replies(uuid, timestamptz, uuid, integer);
DROP FUNCTION IF EXISTS public.share_post_comment(text, text, uuid);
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
    SELECT c.*, u.users_username, u.users_image
      FROM public.share_comment_table c
      JOIN public.users_table u ON u.users_id = c.share_comment_author
     WHERE c.share_quiz_id = v_quiz.share_quiz_id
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
           'by_maker', share_comment_author = v_quiz.share_quiz_owner)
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
CREATE OR REPLACE FUNCTION public.share_post_comment(p_code text, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := public._share_account();
  v_quiz public.share_quiz_table;
  v_body text := regexp_replace(btrim(coalesce(p_body, '')), '\s+', ' ', 'g');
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

  INSERT INTO public.share_comment_table (share_quiz_id, share_comment_author, share_comment_body)
  VALUES (v_quiz.share_quiz_id, v_uid, v_body)
  RETURNING share_comment_id INTO v_id;

  BEGIN
    PERFORM realtime.send(jsonb_build_object('code', v_quiz.share_quiz_code), 'comment', 'share:' || v_quiz.share_quiz_code, false);
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN jsonb_build_object('id', v_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.share_post_comment(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.share_post_comment(text, text) TO authenticated, service_role;
DROP INDEX IF EXISTS public.share_comment_parent_idx;
ALTER TABLE public.share_comment_table DROP COLUMN share_comment_reply_to, DROP COLUMN share_comment_parent;
COMMIT;
