-- schema:   public
-- function: async_rpc(rpc_name text, json_args jsonb, supabase_url text, jwt_token text, version text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.async_rpc(rpc_name text, json_args jsonb, supabase_url text, jwt_token text DEFAULT NULL::text, version text DEFAULT 'v1'::text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
declare
  api_url text;
  token   text := coalesce(jwt_token, '');
begin
  -- Only our own project's PostgREST may be targeted — a caller-supplied host would otherwise be an
  -- SSRF + token-exfiltration vector (the bearer token travels in the request headers).
  IF supabase_url IS NULL
     OR supabase_url !~ '^https://iewqfmkngcgayxbbnpiz\.supabase\.co(/|$)' THEN
    RETURN;
  END IF;
  api_url := supabase_url || '/rest/' || version || '/rpc/' || rpc_name;
  PERFORM net.http_post(
    url := api_url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', token,
      'Authorization', 'Bearer ' || token
    ),
    body := json_args,
    timeout_milliseconds := 15000
  );
exception when others then
  RETURN;  -- fire-and-forget
end;
$function$

