-- schema:   public
-- function: reel_job_say(p_key text, p_post uuid, p_container text, p_url text, p_done boolean, p_why text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_job_say(p_key text, p_post uuid, p_container text DEFAULT NULL::text, p_url text DEFAULT NULL::text, p_done boolean DEFAULT false, p_why text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _reel_worker(p_key) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  UPDATE reel_post_table SET container = coalesce(left(p_container, 60), container), url = coalesce(CASE WHEN p_url ~ '^https://' THEN left(p_url, 300) END, url),
    state = CASE WHEN p_done THEN 'posted' WHEN p_why IS NOT NULL THEN 'failed' ELSE state END, why = left(p_why, 200), done_at = CASE WHEN p_done OR p_why IS NOT NULL THEN now() END WHERE post_id = p_post AND state = 'sending';
  IF NOT FOUND THEN RETURN '{"status": "Reel.gone"}'; END IF;
  IF p_why IS NOT NULL THEN UPDATE reel_setting_table SET note = 'last_failed', daily = daily AND p_why <> 'key', questions = questions AND p_why <> 'key'; ELSIF p_done THEN UPDATE reel_setting_table SET note = NULL; END IF;
  RETURN '{"status": "Reel.ok"}';
END $function$

