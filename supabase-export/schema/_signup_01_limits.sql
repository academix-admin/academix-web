-- _signup_01_limits: how many accounts one place can ask for, and how often a member is written to about it (ACADEMIX_PLAN XII.7, 28 Dec 2026).
-- Before: no limit. A script could make accounts without end, and every try with a member's address sent that member an email.
-- The page takes a ticket here first: this database sees the person's real address, while the sign-up service may only see our own website's.
-- The service (create_supabase_users) then uses the ticket up, once. 300 an hour from one address, as for guests: phone networks, schools
-- and churches put many people behind one. Rollback: _signup_01_limits.rollback.sql (put the old service back first).
BEGIN;
SET LOCAL lock_timeout = '4s';
CREATE TABLE IF NOT EXISTS public.sign_up_ticket_table (
  ticket  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  place   text NOT NULL,                       -- a hash of the address, never the address
  made_at timestamptz NOT NULL DEFAULT now(),
  used_at timestamptz
);
CREATE INDEX IF NOT EXISTS sign_up_ticket_place_idx ON public.sign_up_ticket_table (place, made_at);
ALTER TABLE public.sign_up_ticket_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.sign_up_ticket_table FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.sign_up_ticket() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_place text := md5('sign_up:' || coalesce(nullif(current_setting('request.headers', true), '')::json ->> 'cf-connecting-ip', '-')); v_ticket uuid;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(v_place));   -- one at a time for a place, so a burst cannot slip past the count
  DELETE FROM public.sign_up_ticket_table WHERE place = v_place AND made_at < now() - interval '1 day';
  IF (SELECT count(*) FROM public.sign_up_ticket_table WHERE place = v_place AND made_at > now() - interval '1 hour') >= 300 THEN
    RETURN jsonb_build_object('status', 'SignUp.wait');
  END IF;
  INSERT INTO public.sign_up_ticket_table (place) VALUES (v_place) RETURNING ticket INTO v_ticket;
  RETURN jsonb_build_object('status', 'SignUp.ticket', 'ticket', v_ticket);
END $f$;

-- For the service. true once for a ticket under 30 minutes old.
CREATE OR REPLACE FUNCTION public.sign_up_take(p_ticket uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
BEGIN
  UPDATE public.sign_up_ticket_table SET used_at = now() WHERE ticket = p_ticket AND used_at IS NULL AND made_at > now() - interval '30 minutes';
  RETURN FOUND;
END $f$;

-- For the service. May this member be written to again about somebody using their address? Three times a day at most.
CREATE OR REPLACE FUNCTION public.sign_up_may_tell(p_email text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
DECLARE v_who text := md5('sign_up_tell:' || lower(btrim(coalesce(p_email, ''))));
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext(v_who));
  DELETE FROM public.sign_in_try_table WHERE who = v_who AND at < now() - interval '1 day';
  IF (SELECT count(*) FROM public.sign_in_try_table WHERE who = v_who) >= 3 THEN RETURN false; END IF;
  INSERT INTO public.sign_in_try_table (who, place) VALUES (v_who, 'sign_up');
  RETURN true;
END $f$;
REVOKE ALL ON FUNCTION public.sign_up_ticket(), public.sign_up_take(uuid), public.sign_up_may_tell(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sign_up_ticket() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sign_up_take(uuid), public.sign_up_may_tell(text) TO service_role;

-- Somebody who played as a guest and now signs up.
CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: a guardian may approve from a browser that holds a guest session.
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$' OR coalesce(p_path, '') ~ '^/rpc/(guardian_consent_(view|decide)|sign_in_contact|recovery_contact|sign_up_ticket)$';
$function$;
NOTIFY pgrst, 'reload schema';
COMMIT;
