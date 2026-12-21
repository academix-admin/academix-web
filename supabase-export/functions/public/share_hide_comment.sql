-- schema:   public
-- function: share_hide_comment(p_comment_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_hide_comment(p_comment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := public._share_account();
  v_c public.share_comment_table;
  v_owner uuid;
BEGIN
  SELECT * INTO v_c FROM public.share_comment_table WHERE share_comment_id = p_comment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  SELECT share_quiz_owner INTO v_owner FROM public.share_quiz_table WHERE share_quiz_id = v_c.share_quiz_id;
  IF v_c.share_comment_author <> v_uid AND v_owner <> v_uid THEN
    RAISE EXCEPTION 'share_not_owner';
  END IF;
  UPDATE public.share_comment_table
     SET share_comment_hidden = coalesce(share_comment_hidden, now()),
         share_comment_hidden_by = coalesce(share_comment_hidden_by, CASE WHEN v_c.share_comment_author = v_uid THEN 'author' ELSE 'maker' END)
   WHERE share_comment_id = p_comment_id;
  PERFORM public._share_comments_changed(p_comment_id);
  RETURN jsonb_build_object('hidden', true);
END;
$function$

