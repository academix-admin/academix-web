-- schema:   public
-- function: help_status_save(p_level text, p_en text, p_fr text, p_id bigint)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.help_status_save(p_level text, p_en text DEFAULT ''::text, p_fr text DEFAULT ''::text, p_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  IF p_id IS NOT NULL THEN UPDATE help_status_table SET ended_at = now() WHERE status_id = p_id AND ended_at IS NULL; RETURN '{"status": "Tell.ok"}'; END IF;
  IF p_level IS NULL OR p_level NOT IN ('slow', 'down') THEN RETURN '{"status": "Tell.bad"}'; END IF;
  IF char_length(btrim(p_en)) NOT BETWEEN 5 AND 160 OR char_length(btrim(p_fr)) NOT BETWEEN 5 AND 160 THEN RETURN '{"status": "Tell.short"}'; END IF;
  INSERT INTO help_status_table (level, words, said_by) VALUES (p_level, jsonb_build_object('en', btrim(p_en), 'fr', btrim(p_fr)), auth.uid());
  RETURN '{"status": "Tell.ok"}';
END $function$

