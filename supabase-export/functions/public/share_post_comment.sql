-- schema:   public
-- function: share_post_comment(p_code text, p_body text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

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
