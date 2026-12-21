-- schema:   public
-- function: notify_new_session()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.notify_new_session()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'net'
AS $function$
begin
  perform net.http_post(
    url := 'https://alvrcmblmuxsthzodxwsif6vju0koxgu.lambda-url.eu-north-1.on.aws/',
    headers := jsonb_build_object('Content-Type','application/json'),
    body := jsonb_build_object(
      'secret',     public.notify_secret(),
      'event',      'new_session',
      'session_id', NEW.id,
      'user_id',    NEW.user_id,
      'ip',         host(NEW.ip),
      'user_agent', NEW.user_agent,
      'created_at', NEW.created_at
    )
  );
  return NEW;
exception when others then
  return NEW;
end;
$function$

