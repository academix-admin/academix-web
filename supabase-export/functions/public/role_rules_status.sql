-- schema:   public
-- function: role_rules_status(p_rules jsonb, p_metrics jsonb)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.role_rules_status(p_rules jsonb, p_metrics jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'kind',    e.r->>'kind',
           'target',  (e.r->>'min')::numeric,
           'current', COALESCE((p_metrics->>(e.r->>'kind'))::numeric, 0),
           'met',     COALESCE(p_metrics ? (e.r->>'kind')
                               AND (p_metrics->>(e.r->>'kind'))::numeric >= (e.r->>'min')::numeric, false)
         ) ORDER BY e.ord), '[]'::jsonb)
  FROM jsonb_array_elements(COALESCE(p_rules, '[]'::jsonb)) WITH ORDINALITY AS e(r, ord)
$function$;
