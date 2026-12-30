-- schema:   public
-- function: reel_remove(p_reel text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_remove(p_reel text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF EXISTS (SELECT 1 FROM reel_post_table WHERE reel = p_reel AND state = 'sending') THEN RETURN '{"status": "Reel.busy"}'; END IF;
  DELETE FROM reel_post_table WHERE reel = p_reel AND state IN ('line', 'now');
  UPDATE reel_table SET gone_at = now() WHERE reel = p_reel AND gone_at IS NULL;
  RETURN '{"status": "Reel.ok"}';
END $function$

