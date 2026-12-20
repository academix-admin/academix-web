-- Share loop S4 fix (20 Dec): a hidden comment leaves every open page, not only the hider's.
--
-- _share_04 broadcast `comment` on share:<code> when a comment was POSTED, but hiding one (by its
-- author, the quiz's maker, or the third report) sent nothing, so other open pages kept showing it
-- until they reloaded. Found by the S4 click-through. Both functions are replaced with the same
-- bodies plus the broadcast. Rollback: re-apply the two functions from _share_04_comments.sql.

-- ---------------------------------------------------------------- CHECK (read only)
SELECT to_regprocedure('public.share_hide_comment(uuid)') IS NOT NULL AS has_hide,
       to_regprocedure('public.share_report_comment(uuid)') IS NOT NULL AS has_report;

-- ---------------------------------------------------------------- APPLY
BEGIN;

-- Tells open pages of the comment's quiz that its comments changed. Never fails the caller.
CREATE OR REPLACE FUNCTION public._share_comments_changed(p_comment_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path = ''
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
$function$;
REVOKE ALL ON FUNCTION public._share_comments_changed(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.share_report_comment(p_comment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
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
$function$;

CREATE OR REPLACE FUNCTION public.share_hide_comment(p_comment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path = ''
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
$function$;

COMMIT;
