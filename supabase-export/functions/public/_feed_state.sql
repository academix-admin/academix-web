-- schema:   public
-- function: _feed_state()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_state()
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE h json; s text;
BEGIN
  h := nullif(current_setting('request.headers', true), '')::json;
  s := coalesce(h ->> 'cf-region-code', (SELECT r.state_code FROM resolve_ip_geo(btrim(split_part(h ->> 'x-forwarded-for', ',', 1))::inet) r));
  RETURN nullif(upper(s), '');
EXCEPTION WHEN others THEN RETURN NULL;
END $function$

