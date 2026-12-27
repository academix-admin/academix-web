-- schema:   public
-- function: _control_into(p_control jsonb, p_from text, p_into text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._control_into(p_control jsonb, p_from text, p_into text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN p_control ? p_into OR coalesce(p_control -> p_from, p_control -> 'en') IS NULL THEN '{}'::jsonb ELSE jsonb_build_object(p_into, coalesce(p_control -> p_from, p_control -> 'en')) END;
$function$

