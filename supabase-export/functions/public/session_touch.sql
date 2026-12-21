-- schema:   public
-- function: session_touch()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.session_touch()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'auth', 'public'
AS $function$
declare
  v_sid uuid := nullif(current_setting('request.jwt.claims', true)::json ->> 'session_id', '')::uuid;
  v_uid uuid := auth.uid();
begin
  if v_sid is null or v_uid is null then return; end if;
  if public.session_gate_status() is not null then return; end if; -- locked/revoked: no-op
  insert into public.session_locks(session_id, user_id, unlocked_until, updated_at)
    values (v_sid, v_uid, now() + public.session_idle_window(), now())
    on conflict(session_id) do update set unlocked_until = excluded.unlocked_until, updated_at = now();
end;
$function$

