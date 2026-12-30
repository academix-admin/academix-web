-- schema:   public
-- function: grow_decide(p_run uuid, p_yes boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.grow_decide(p_run uuid, p_yes boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Grow.not_allowed"}'; END IF;
  IF p_yes THEN
    IF NOT _grow_send(p_run, auth.uid()) THEN RETURN '{"status": "Grow.gone"}'; END IF;
  ELSE
    UPDATE grow_run_table SET state = 'no', decided_by = auth.uid(), decided_at = now() WHERE run_id = p_run AND state = 'waiting';
    IF NOT FOUND THEN RETURN '{"status": "Grow.gone"}'; END IF;
  END IF;
  RETURN '{"status": "Grow.ok"}';
END $function$

