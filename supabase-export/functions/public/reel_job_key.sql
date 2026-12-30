-- schema:   public
-- function: reel_job_key(p_key text, p_new text, p_seconds integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_job_key(p_key text, p_new text, p_seconds integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _reel_worker(p_key) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF char_length(coalesce(p_new, '')) NOT BETWEEN 40 AND 1000 OR p_seconds NOT BETWEEN 86400 AND 31536000 THEN RETURN '{"status": "Reel.bad"}'; END IF;
  PERFORM _reel_key('instagram_key', p_new);
  UPDATE reel_setting_table SET key_until = now() + make_interval(secs => p_seconds) WHERE instagram_id IS NOT NULL;
  RETURN '{"status": "Reel.ok"}';
END $function$

