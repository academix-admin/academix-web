-- schema:   public
-- function: play_grant_issue(p_user uuid, p_session uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.play_grant_issue(p_user uuid, p_session uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  INSERT INTO play_grant_table (session_id, users_id, granted_at, expires_at, games, spent)
  VALUES (p_session, p_user, now(), now() + ((public._play_grant_rules()->>'minutes')::int * INTERVAL '1 minute'), 0, 0)
  ON CONFLICT (session_id) DO UPDATE SET users_id = EXCLUDED.users_id, granted_at = now(), expires_at = EXCLUDED.expires_at, games = 0, spent = 0
$function$;
