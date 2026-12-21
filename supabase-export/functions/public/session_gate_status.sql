-- schema:   public
-- function: session_gate_status()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.session_gate_status()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'auth', 'public'
AS $function$
declare
  v_claims json := nullif(current_setting('request.jwt.claims', true), '')::json;
  v_role   text := v_claims ->> 'role';
  v_sid    uuid := nullif(v_claims ->> 'session_id', '')::uuid;
  v_created        timestamptz;
  v_unlocked_until timestamptz;
begin
  -- Fail-open: only gate genuine authenticated end-user requests that carry a session id.
  if v_role is distinct from 'authenticated' or v_sid is null then
    return null;
  end if;

  -- Revocation — the session row is gone: this JWT belongs to a logged-out device.
  select s.created_at into v_created from auth.sessions s where s.id = v_sid;
  if not found then
    return 'session_revoked';
  end if;

  -- App-lock — a fresh session is implicitly unlocked for one idle window from creation;
  -- a PIN unlock (session_locks row) overrides that with a rolling window.
  select sl.unlocked_until into v_unlocked_until
    from public.session_locks sl where sl.session_id = v_sid;
  if v_unlocked_until is null then
    v_unlocked_until := v_created + public.session_idle_window();
  end if;
  if now() > v_unlocked_until then
    return 'app_locked';
  end if;

  return null;
end;
$function$

