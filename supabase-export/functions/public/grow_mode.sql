-- schema:   public
-- function: grow_mode(p_play text, p_mode text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.grow_mode(p_play text, p_mode text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Grow.not_allowed"}'; END IF;
  IF p_mode IS NULL OR p_mode NOT IN ('off', 'ask', 'auto') THEN RETURN '{"status": "Grow.bad_mode"}'; END IF;
  UPDATE grow_play_table SET mode = p_mode, note = NULL, changed_by = auth.uid(), changed_at = now() WHERE play = p_play;
  IF NOT FOUND THEN RETURN '{"status": "Grow.gone"}'; END IF;
  IF p_mode = 'off' THEN UPDATE grow_run_table SET state = 'no', decided_by = auth.uid(), decided_at = now() WHERE play = p_play AND state = 'waiting'; END IF;
  RETURN '{"status": "Grow.ok"}';
END $function$

