-- schema:   public
-- function: share_post_comment(p_code text, p_body text, p_parent uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_post_comment(p_code text, p_body text, p_parent uuid DEFAULT NULL::uuid)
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
$function$

