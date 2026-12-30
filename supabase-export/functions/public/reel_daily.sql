-- schema:   public
-- function: reel_daily(p_on boolean, p_questions boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.reel_daily(p_on boolean, p_questions boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Reel.not_allowed"}'; END IF;
  IF (p_on OR p_questions) AND (SELECT instagram_id IS NULL FROM reel_setting_table) THEN RETURN '{"status": "Reel.not_connected"}'; END IF;
  UPDATE reel_setting_table SET daily = coalesce(p_on, daily), questions = coalesce(p_questions, questions), note = NULL, changed_by = auth.uid(), changed_at = now();
  RETURN '{"status": "Reel.ok"}';
END $function$

