-- schema:   public
-- function: session_unlock(p_session_id uuid, p_user_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.session_unlock(p_session_id uuid, p_user_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'auth', 'public'
AS $function$
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' and session_user <> 'service_role' then
    raise exception 'session_unlock: forbidden';
  end if;
  insert into public.session_locks(session_id, user_id, unlocked_until, updated_at)
    values (p_session_id, p_user_id, now() + public.session_idle_window(), now())
    on conflict(session_id) do update set unlocked_until = excluded.unlocked_until, updated_at = now();
end;
$function$

