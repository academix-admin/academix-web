-- schema:   public
-- function: _share_comments_changed(p_comment_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_comments_changed(p_comment_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE v_code text;
BEGIN
  SELECT q.share_quiz_code INTO v_code
    FROM public.share_comment_table c JOIN public.share_quiz_table q ON q.share_quiz_id = c.share_quiz_id
   WHERE c.share_comment_id = p_comment_id;
  IF v_code IS NOT NULL THEN
    PERFORM realtime.send(jsonb_build_object('code', v_code), 'comment', 'share:' || v_code, false);
  END IF;
EXCEPTION WHEN others THEN
  NULL;
END;
$function$

