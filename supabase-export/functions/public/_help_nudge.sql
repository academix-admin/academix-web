-- schema:   public
-- function: _help_nudge(p_topic text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._help_nudge(p_topic text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN PERFORM realtime.send('{}'::jsonb, 'new', p_topic, false); EXCEPTION WHEN OTHERS THEN NULL; END $function$

