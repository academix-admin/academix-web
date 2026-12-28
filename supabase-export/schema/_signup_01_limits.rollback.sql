-- Put the old create_supabase_users back first: the new one asks for a ticket.
BEGIN;
CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  -- _consent_01: a guardian may approve from a browser that holds a guest session.
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$' OR coalesce(p_path, '') ~ '^/rpc/(guardian_consent_(view|decide)|sign_in_contact|recovery_contact)$';
$function$;
DROP FUNCTION IF EXISTS public.sign_up_ticket();
DROP FUNCTION IF EXISTS public.sign_up_take(uuid);
DROP FUNCTION IF EXISTS public.sign_up_may_tell(text);
DROP TABLE IF EXISTS public.sign_up_ticket_table;
NOTIFY pgrst, 'reload schema';
COMMIT;
