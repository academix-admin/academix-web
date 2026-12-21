-- schema:   public
-- function: share_report_comment(p_comment_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_report_comment(p_comment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := public._share_account();
  v_reports int;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.share_comment_table WHERE share_comment_id = p_comment_id AND share_comment_hidden IS NULL) THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  INSERT INTO public.share_comment_report_table (share_comment_id, share_report_by)
  VALUES (p_comment_id, v_uid) ON CONFLICT DO NOTHING;
  SELECT count(*) INTO v_reports FROM public.share_comment_report_table WHERE share_comment_id = p_comment_id;
  IF v_reports >= 3 THEN
    UPDATE public.share_comment_table SET share_comment_hidden = now(), share_comment_hidden_by = 'reports'
     WHERE share_comment_id = p_comment_id AND share_comment_hidden IS NULL;
    PERFORM public._share_comments_changed(p_comment_id);
  END IF;
  RETURN jsonb_build_object('reported', true, 'hidden', v_reports >= 3);
END;
$function$

