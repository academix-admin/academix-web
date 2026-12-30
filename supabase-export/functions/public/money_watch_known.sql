-- schema:   public
-- function: money_watch_known(p_kind text, p_ref text, p_measure numeric, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.money_watch_known(p_kind text, p_ref text, p_measure numeric, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_note text := btrim(coalesce(p_note, ''));
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Watch.not_allowed"}'; END IF;
  IF char_length(v_note) NOT BETWEEN 3 AND 200 THEN RETURN '{"status": "Watch.why"}'; END IF;
  UPDATE money_watch_table SET known_at = now(), known_by = auth.uid(), known_note = v_note WHERE kind = p_kind AND ref = p_ref AND measure = p_measure AND ended_at IS NULL AND known_at IS NULL;
  RETURN CASE WHEN FOUND THEN '{"status": "Watch.ok"}'::jsonb ELSE '{"status": "Watch.gone"}'::jsonb END;
END $function$

