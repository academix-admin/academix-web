-- schema:   public
-- function: feed_ask_check(p_quiz uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_ask_check(p_quiz uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := _share_account();
BEGIN
  IF (SELECT count(*) FROM feed_quiz_table WHERE maker = v_uid AND ask_at > now() - interval '1 day') >= 5 THEN RETURN '{"status": "Feed.ask_later"}'; END IF;
  UPDATE feed_quiz_table SET ask_at = now() WHERE share_quiz_id = p_quiz AND maker = v_uid AND ask_at IS NULL AND checked_at IS NULL AND hidden_at IS NULL;
  RETURN CASE WHEN FOUND OR EXISTS (SELECT 1 FROM feed_quiz_table WHERE share_quiz_id = p_quiz AND maker = v_uid AND ask_at IS NOT NULL) THEN '{"status": "Feed.ok"}' ELSE '{"status": "Feed.gone"}' END::jsonb;
END $function$

