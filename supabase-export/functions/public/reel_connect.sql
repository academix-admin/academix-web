-- schema:   public
-- function: reel_connect(p_id text, p_name text, p_key text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_connect(p_id text, p_name text, p_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF p_id IS NULL THEN
    PERFORM _reel_key('instagram_key', 'none');
    UPDATE reel_setting_table SET instagram_id = NULL, instagram_name = NULL, key_until = NULL, daily = false, questions = false, note = NULL, changed_by = auth.uid(), changed_at = now();
    DELETE FROM reel_post_table WHERE state IN ('line', 'now');
    RETURN '{"status": "Reel.ok"}';
  END IF;
  IF p_id !~ '^[0-9]{5,30}$' OR char_length(coalesce(p_key, '')) NOT BETWEEN 40 AND 1000 OR coalesce(p_name, '') !~ '^[A-Za-z0-9._]{1,40}$' THEN RETURN '{"status": "Reel.bad"}'; END IF;
  PERFORM _reel_key('instagram_key', p_key);
  UPDATE reel_setting_table SET instagram_id = p_id, instagram_name = p_name, key_until = now() + interval '60 days', note = NULL, changed_by = auth.uid(), changed_at = now();
  RETURN '{"status": "Reel.ok"}';
END $function$

