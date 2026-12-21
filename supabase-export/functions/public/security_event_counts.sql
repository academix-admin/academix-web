-- schema:   public
-- function: security_event_counts(p_since interval)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.security_event_counts(p_since interval DEFAULT '01:00:00'::interval)
 RETURNS TABLE(event_type text, users_id uuid, occurrences bigint)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT event_type, users_id, count(*) AS occurrences
  FROM public.security_audit_log
  WHERE occurred_at >= now() - p_since
  GROUP BY event_type, users_id
  HAVING count(*) > 1
  ORDER BY count(*) DESC;
$function$

