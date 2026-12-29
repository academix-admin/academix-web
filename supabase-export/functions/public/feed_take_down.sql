-- schema:   public
-- function: feed_take_down(p_quiz uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_take_down(p_quiz uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account();
BEGIN
  UPDATE feed_quiz_table SET hidden_at = now(), hidden_why = CASE WHEN maker = v_uid THEN 'maker' ELSE 'examiner' END
   WHERE share_quiz_id = p_quiz AND hidden_at IS NULL AND (maker = v_uid OR public._may('creators'));
  RETURN jsonb_build_object('status', CASE WHEN FOUND THEN 'Feed.ok' ELSE 'Feed.gone' END);
END $function$

