-- schema:   public
-- function: feed_ask_decide(p_quiz uuid, p_ok boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_ask_decide(p_quiz uuid, p_ok boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := auth.uid(); f feed_quiz_table;
BEGIN
  IF NOT public._may('creators') THEN RETURN '{"status": "Feed.not_allowed"}'; END IF;
  UPDATE feed_quiz_table SET checked_at = CASE WHEN p_ok THEN now() END, checked_by = CASE WHEN p_ok THEN v_uid END, ask_no_at = CASE WHEN NOT p_ok THEN now() END
   WHERE share_quiz_id = p_quiz AND p_ok IS NOT NULL AND ask_at IS NOT NULL AND ask_no_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL AND maker <> v_uid RETURNING * INTO f;
  IF NOT FOUND THEN RETURN '{"status": "Feed.gone"}'; END IF;
  PERFORM _notify(f.maker, CASE WHEN p_ok THEN 'quiz_checked' ELSE 'quiz_not_checked' END, 'ask:' || p_quiz, jsonb_build_object('quiz', p_quiz, 'title', (SELECT share_quiz_title FROM share_quiz_table WHERE share_quiz_id = p_quiz)));
  RETURN '{"status": "Feed.ok"}';
END $function$

